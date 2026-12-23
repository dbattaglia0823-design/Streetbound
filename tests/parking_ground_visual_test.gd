extends SceneTree
## Regression: parking lots, static vehicle art and greenery are sourced from
## existing models and world-space materials, not detached hand-painted tiles.
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const TrafficCar = preload("res://scripts/world/traffic_car.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, condition: bool, info: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if condition else "FAIL",label,info])
	if not condition:
		failures.append(label)

func _check_stall_layout() -> void:
	var access=preload("res://scripts/world/parking_access.gd")
	var lot: Dictionary={"size":[60.0,40.0],"stall_width":3.0,"stall_direction":"vertical"}
	var stalls: Array[Dictionary]=access.stall_layout(lot)
	check("vertical_lot_has_real_stalls",not stalls.is_empty())
	var sizes_ok:=true
	var aisle_ok:=false
	for stall in stalls:
		var c: PackedVector2Array=stall.corners
		sizes_ok=sizes_ok and is_equal_approx(c[0].distance_to(c[1]),5.5) and is_equal_approx(c[1].distance_to(c[2]),3.0) and is_zero_approx(c[0].x-c[1].x)
		for other in stalls:
			if int(stall.row)==0 and int(other.row)==1 and int(stall.column)==int(other.column):
				aisle_ok=aisle_ok or is_equal_approx(Vector2(stall.open).distance_to(Vector2(other.open)),6.0)
	check("stalls_have_full_size_and_face_driving_aisle",sizes_ok and aisle_ok)
	lot.stall_direction="horizontal"
	stalls=access.stall_layout(lot)
	var horizontal_ok:=not stalls.is_empty()
	for stall in stalls:
		var c: PackedVector2Array=stall.corners
		horizontal_ok=horizontal_ok and is_zero_approx(c[0].y-c[1].y)
	check("horizontal_direction_rotates_stalls_not_lot",horizontal_ok)
	lot.stall_direction="vertical"
	lot.road_access={"side":2,"entry":[0.0,-20.0],"outward":[0.0,-1.0],"road":[0.0,-25.0]}
	stalls=access.stall_layout(lot)
	var clear:=not stalls.is_empty()
	for stall in stalls:
		for corner in stall.corners:
			clear=clear and absf(corner.x)>=3.99
	check("entrance_has_clear_cross_aisle",clear)
	lot.erase("road_access")
	lot.parking_outline=[[-.5,-.5],[.5,-.5],[.5,0.0],[0.0,0.0],[0.0,.5],[-.5,.5]]
	stalls=access.stall_layout(lot)
	var inside:=not stalls.is_empty()
	for stall in stalls:
		for corner in stall.corners:inside=inside and access.lot_contains(lot,corner)
	check("irregular_lot_has_only_complete_stalls",inside)
	lot={"size":[6.0,6.0]}
	check("small_lot_does_not_paint_impossible_bays",access.stall_layout(lot).is_empty())

func run() -> void:
	_check_stall_layout()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var world: MorrowCoast = main.ground
	main.vehicle.set_physics_process(false)
	await physics_frame
	var lots := 0
	var aprons := 0
	var parked := 0
	var planted := 0
	var models := {}
	var valid_models := true
	var collision_preserved := true
	for prop in world.data.props:
		match str(prop.kind):
			"lot":
				lots += 1
			"forecourt":
				aprons += 1
			"garden", "planter", "island", "tree", "pine", "palm":
				planted += 1
			"decorative_vehicle":
				parked+=1
				collision_preserved=collision_preserved and bool(prop.get("solid",false))
				models[str(prop.get("asset_path",""))]=true
	# Shared generated traffic-model selection is still checked directly
	# using deterministic synthetic seeds, not old prebaked parked props.
	for seed_value in range(TrafficCar.model_count()):
		var art: Dictionary=Scenery.parked_art_for(seed_value)
		var live_art: Dictionary=TrafficCar.appearance_for(seed_value)
		valid_models=valid_models and not art.is_empty() and art.texture==live_art.texture and art.region==live_art.region
	check("production_parking_lots_exist",lots >= 1,lots)
	check("authored_parking_regions_exist",lots>=1)
	check("parked_cars_exist",parked >= 1,parked)
	check("parked_cars_use_live_traffic_textures",valid_models)
	check("authored_decorative_vehicles_keep_valid_assets",models.keys().all(func(path):return not str(path).is_empty()))
	check("authored_decorative_vehicles_have_model_variation",models.size() >= 2,models.keys())
	check("shrubbery_and_gardens_exist",planted >= 1,planted)
	var cutout: String = preload("res://scripts/world/scenery_cutout.tres").shader.code
	var ground: String = preload("res://scripts/world/mountain_ground.tres").shader.code
	check("parking_asphalt_has_world_space_grain",
		cutout.contains("MODEL_MATRIX") and cutout.contains("world_px") and
		cutout.contains("parking_asphalt_detail") and cutout.contains("aggregate"))
	check("atlas_alpha_cutout_is_preserved",
		cutout.contains("smoothstep(0.12,0.90,COLOR.a)"))
	check("grass_has_world_space_soil_patches",
		ground.contains("world_m * 0.072") and ground.contains("soil_exposure") and
		ground.contains("earthy"))
	# Procedural art stays in the existing cached scenery Node2D.
	var chunk: Node = world.chunks.values()[0]
	var has_scenery := false
	for child in chunk.get_children():
		if child.get_script() == Scenery:
			has_scenery = true
	check("parking_uses_cached_chunk_scenery",has_scenery)
	print("PARKING / GROUND / SHRUBBERY TESTS: ",
		"PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
