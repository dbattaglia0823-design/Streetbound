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
	var wide:Dictionary={"p":[0.0,0.0],"size":[42.0,28.0],"angle":0.0,"stall_width":3.2,"stall_direction":"vertical"}
	var anchored:Array[Dictionary]=access.stall_layout(wide)
	check("outer_banks_anchor_to_both_curb_edges",anchored.any(func(bay):return is_equal_approx(float(bay.head.y),-13.0)) and anchored.any(func(bay):return is_equal_approx(float(bay.head.y),13.0)))
	check("outer_corners_fill_without_blank_six_metre_ends",anchored.size()==26 and anchored.any(func(bay):return Array(bay.corners).any(func(q):return q.x<-19.0)) and anchored.any(func(bay):return Array(bay.corners).any(func(q):return q.x>19.0)),anchored.size())
	var review=preload("res://scripts/dev/native_parking_review.gd")
	var occupied:Dictionary={"p":[100.0,100.0],"size":[42.0,28.0],"angle":deg_to_rad(28.0),"stall_width":3.2,"stall_direction":"vertical"}
	var empty:=access.stall_layout(occupied)
	var original:=preload("res://tests/parking_legacy_layout.gd").stall_layout(occupied)
	check("rotated_large_pad_expands_and_preserves_every_previous_grid_bay",original.size()==18 and empty.size()==26 and original.all(func(old):return empty.any(func(bay):return bay.row==old.row and bay.column==old.column and bay.corners==old.corners)),[original.size(),empty.size()])
	var midpoint:Vector2=empty[0].head.lerp(empty[0].open,.5).rotated(occupied.angle)+Vector2(100,100)
	var car:Dictionary={"type":"decorative_vehicle","id":"car","x":midpoint.x,"y":midpoint.y,"rotation":28.0,"assetSize":[2.45,5.5],"assetCollision":"solid"}
	var parked:=car.duplicate(true);parked.type="parked_car";parked.id="parked"
	var occupied_props:Array=[car,parked]
	occupied_props=JSON.parse_string(JSON.stringify(occupied_props))
	occupied.stall_blockers=review.source_solids(occupied,occupied_props,review.solid_index(occupied_props))
	check("saved_vehicle_occupancy_never_removes_painted_native_stall",occupied.stall_blockers.is_empty() and access.stall_layout(occupied)==empty)
	var fixed:=car.duplicate(true);fixed.type="barrier";fixed.id="wall";fixed.assetSize=[2.0,2.0];occupied_props.append(fixed)
	occupied.stall_blockers=review.source_solids(occupied,occupied_props,review.solid_index(occupied_props))
	check("fixed_solid_still_removes_unusable_native_bay",access.stall_layout(occupied).size()<empty.size())
	var vehicle_catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
	var truck_size:Vector2=vehicle_catalog.display_size_px(vehicle_catalog.find_by_id("ford-f150"))/20.0
	check("commercial_bays_contain_scaled_truck_body",not anchored.is_empty() and anchored.all(func(bay):return bay.corners[0].distance_to(bay.corners[1])>=truck_size.y and bay.corners[1].distance_to(bay.corners[2])>=truck_size.x),truck_size)
	var driveway:Dictionary={"size":[14,11],"stall_direction":"horizontal","stall_width":3.2,"road_access":{"side":2,"entry":[0,-5.5],"road":[0,-15.5],"outward":[0,-1]}}
	var compact_size:Vector2=vehicle_catalog.display_size_px(vehicle_catalog.find_by_id("ford-fiesta"))/20.0
	var small_drive:Array[Dictionary]=access.stall_layout(driveway)
	check("private_single_aisle_keeps_two_compact_bays",small_drive.size()>=2 and small_drive.all(func(bay):return bay.corners[0].distance_to(bay.corners[1])>=compact_size.y and bay.corners[1].distance_to(bay.corners[2])>=compact_size.x),compact_size)
	var compact_pair:Dictionary={"size":[21,18],"stall_direction":"horizontal","stall_width":3.2,"road_access":{"side":2,"entry":[0,-9],"road":[0,-20],"outward":[0,-1]}}
	var paired:Array[Dictionary]=access.stall_layout(compact_pair)
	check("compact_pair_retains_both_banks_and_direct_aisle",paired.size()==10 and paired.all(func(bay):return is_equal_approx(bay.corners[0].distance_to(bay.corners[1]),5.5)),paired.size())
	var narrow:Dictionary={"size":[56.58,12.94],"stall_direction":"vertical","road_access":{"side":2,"entry":[0,-6.47],"road":[0,-16],"outward":[0,-1]}}
	var small:Array[Dictionary]=access.stall_layout(narrow)
	check("narrow_single_bank_starts_at_far_curb_and_keeps_turn_aisle",small.size()>=4 and small.all(func(bay):return is_equal_approx(float(bay.head.y),5.97)))
	# Block the bay and separately the maneuver envelope in front of it.
	var one:Dictionary=anchored[0]
	var lead:Vector2=one.open
	var head:Vector2=one.head
	wide.stall_blockers=[access.blocker_box(wide,head.lerp(lead,.5),Vector2(1,1),0.0)]
	var removed:Array[Dictionary]=access.stall_layout(wide)
	check("solid_footprint_excludes_real_bay",removed.size()<anchored.size() and not removed.any(func(bay):return bay.row==one.row and bay.column==one.column))
	wide.stall_blockers=[access.blocker_box(wide,lead+(lead-head).normalized()*3.0,Vector2(1,1),0.0)]
	removed=access.stall_layout(wide)
	check("solid_in_aisle_excludes_unusable_bay",removed.size()<anchored.size() and not removed.any(func(bay):return bay.row==one.row and bay.column==one.column))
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
