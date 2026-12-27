extends SceneTree
## An authored map must launch the REAL driving scene: same streamed junctions,
## AI lane network, audio, HUD, map, car menu and vehicle physics as Testing Map.
const Library=preload("res://scripts/dev/native_map_library.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const Weather=preload("res://scripts/world/weather_conditions.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const TrafficCar=preload("res://scripts/world/traffic_car.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const ResourceService=preload("res://scripts/world/vehicle_damage_service.gd")
var failures: Array[String]=[]

func _initialize() -> void:
	call_deferred("_run")

func check(name: String,ok: bool,detail: Variant="") -> void:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,str(detail)])
	if not ok:failures.append(name)

func road(id: int,name: String,coords: Array) -> Dictionary:
	var points: Array=[]
	for p in coords:points.append({"x":p[0],"y":p[1]})
	return {"id":"road-%d"%id,"name":name,"roadClass":"city",
		"surface":"asphalt","width":12,"lanes":2,"points":points}

func _run() -> void:
	var folder: String="user://streetbound-maps/full-game-test-%d"%Time.get_ticks_usec()
	OS.set_environment("STREETBOUND_MAP_LIBRARY",folder)
	var doc: Dictionary=Library.create("Full Game Custom Test",1200,1000,"grass")
	doc["roads"]=[
		road(0,"East West",[[100,500],[1100,500]]),
		road(1,"North South",[[500,100],[500,900]]),
		road(2,"T Branch",[[840,500],[840,780]])]
	# Two maintained gravel tracks inside the rocky terrain exercise the
	# baked world query and junction contact, not just synthetic fixtures.
	var gravel_track:=road(3,"Gravel track",[[255,680],[345,680]])
	gravel_track.surface="gravel"
	var gravel_branch:=road(4,"Gravel branch",[[290,660],[290,695]])
	gravel_branch.surface="gravel"
	doc.roads.append(gravel_track)
	doc.roads.append(gravel_branch)
	# Overlapping and distant authored polygons exercise the real surface
	# broad phase without changing the source-order grip semantics.
	doc["regions"]=[
		{"id":"region-perf-water","biome":"lake","points":[{"x":30,"y":30},{"x":170,"y":30},{"x":170,"y":170},{"x":30,"y":170}]},
		{"id":"region-perf-dirt","biome":"dirt","points":[{"x":75,"y":75},{"x":130,"y":75},{"x":130,"y":130},{"x":75,"y":130}]},
		{"id":"region-perf-distant","biome":"lake","points":[{"x":1000,"y":800},{"x":1100,"y":800},{"x":1100,"y":900},{"x":1000,"y":900}]},
		{"id":"region-gravel-contact","biome":"rock","points":[{"x":250,"y":650},{"x":350,"y":650},{"x":350,"y":750},{"x":250,"y":750}]},
		{"id":"region-sand-contact","biome":"desert","points":[{"x":650,"y":650},{"x":750,"y":650},{"x":750,"y":750},{"x":650,"y":750}]}]
	doc["markers"]=[
		{"id":"marker-0","type":"player_spawn","name":"Spawn","x":480,"y":500,"rotation":90.0},
		{"id":"marker-1","type":"mission","name":"Map Mission","x":480,"y":500,
			"rotation":0.0,"properties":{"race_id":"race-0","radius_m":12}},
		{"id":"marker-2","type":"fast_travel","name":"Station West","x":500,"y":500,
			"rotation":0.0,"properties":{"radius_m":12}},
		{"id":"marker-3","type":"fast_travel","name":"Station East","x":800,"y":500,
			"rotation":0.0,"properties":{"radius_m":12}},
		{"id":"marker-4","type":"traffic_spawn","name":"Traffic Start","x":620,"y":500,
			"rotation":0.0,"properties":{"traffic_weight":8}},
		{"id":"marker-5","type":"garage","name":"Test Garage","x":700,"y":500,
			"rotation":0.0,"properties":{"radius_m":12}},
		{"id":"marker-6","type":"dealership","name":"Test showroom","x":950,"y":500,"rotation":0.0,
			"properties":{"radius_m":12,"dealer_inventory":[str(Catalog.all()[0].id)]}}]
	doc["props"]=[{"id":"prop-house","name":"House","type":"house","assetId":"game-house",
		"x":280,"y":280,"scale":1.0,"rotation":0.0}]
	doc["races"]=[{"id":"race-0","name":"Map Race","mode":"sprint","laps":1,
		"points":[{"x":200,"y":500},{"x":800,"y":500}],"enemy_starts":[]}]
	var file: String=Library.save(doc,"full-test.world.json")
	check("custom_map_saved_without_touching_main_world",not file.is_empty())
	var source_path: String=Library.folder().path_join(file)
	var archive: String=Library.folder().path_join(file+".test-drive.stream.json")
	var process_output: Array=[]
	var result: int=OS.execute("python" if OS.get_name()=="Windows" else "python3",PackedStringArray([
		ProjectSettings.globalize_path("res://tools/build_custom_test_world.py"),
		"--source",ProjectSettings.globalize_path(source_path),
		"--output",ProjectSettings.globalize_path(archive)]),process_output,true)
	check("temporary_full_game_archive_baked",result==0 and FileAccess.file_exists(archive),process_output)
	if result!=0:
		print("FULL GAME CUSTOM TEST DRIVE: FAIL");quit(1);return
	set_meta("streetbound_test_drive_archive",archive)
	set_meta("streetbound_test_drive_map",file)
	var resource_before:=FileAccess.get_file_as_bytes(ResourceService.RESOURCE_PATH) if FileAccess.file_exists(ResourceService.RESOURCE_PATH) else PackedByteArray()
	var ownership_before:=FileAccess.get_file_as_bytes(Ownership.SAVE_PATH) if FileAccess.file_exists(Ownership.SAVE_PATH) else PackedByteArray()
	var saved_model:=Ownership.new()
	var main: Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 16:await process_frame
	var world: Node=main.ground
	check("uses_real_active_world_gameplay_world",bool(main.custom_test_drive) and
		world.initialization_complete and world.data.get("editor_custom_test_drive",false))
	var nearby_candidates: PackedInt32Array=world._terrain_candidates(Vector2(100,100))
	check("terrain_broad_phase_excludes_distant_region",nearby_candidates==PackedInt32Array([2,1,0]),nearby_candidates)
	check("terrain_query_preserves_overlay_priority",world.surface_at(Vector2(100,100)*20).name=="DIRT")
	var terrain_config:=VehicleConfig.new()
	terrain_config.gravel_contact=1.38
	terrain_config.dirt_contact=1.46
	terrain_config.sand_contact=1.55
	for sample in [[Vector2(100,100),"DIRT",.48],[Vector2(300,700),"GRAVEL",.58],[Vector2(700,700),"SAND",.40]]:
		var contact: Dictionary=world.surface_at(Vector2(sample[0])*20.0)
		var material: String=sample[1]
		var road: Dictionary=Coast.road_contact(material)
		check("terrain_matches_road_contact_"+material,contact.name==road.name and is_equal_approx(float(contact.grip),float(sample[2])) and not contact.get("on_road",false) and road.on_road,contact)
		check("terrain_matches_road_equipment_and_rain_"+material,is_equal_approx(terrain_config.effective_surface_grip(str(contact.name),float(contact.grip))*Weather.grip_multiplier(str(contact.name),1.0),terrain_config.effective_surface_grip(material,float(road.grip))*Weather.grip_multiplier(material,1.0)))
	for pair in [["sand","SAND"],["beach","SAND"],["gravel","GRAVEL"],["mountain","GRAVEL"]]:
		check("terrain_alias_"+str(pair[0]),Coast.terrain_contact(str(pair[0]))==Coast.road_contact(str(pair[1]),false))
	for point in [Vector2(320,680),Vector2(290,680)]:
		var road_sample:Dictionary=world.surface_at(point*20.0)
		check("maintained_gravel_road_and_junction_contact_"+str(point),road_sample.name=="GRAVEL" and road_sample.get("on_road",false) and is_equal_approx(float(road_sample.grip),.58),road_sample)
	check("roads_override_underlying_terrain",world.surface_at(Vector2(500,500)*20.0).name=="ASPHALT")
	check("terrain_query_preserves_underlying_water",world.surface_at(Vector2(45,45)*20).name=="WATER")
	check("terrain_query_cross_cell_remains_correct",world.surface_at(Vector2(1050,850)*20).name=="WATER")
	check("terrain_query_reuses_candidate_order",world._terrain_candidates(Vector2(100,100))==nearby_candidates)
	check("production_baked_intersections_exist",world.data.junctions.size()>=2 and
		world._junction_polygons.size()==world.data.junctions.size())
	var visual_junctions:=false
	for chunk in world.chunks.values():
		if not chunk.junction_list.is_empty():visual_junctions=true;break
	check("streamed_world_contains_real_intersection_render_batches",visual_junctions)
	var ambient: Node=world.get_node_or_null("AmbientTraffic")
	check("uses_real_traffic_with_connected_junction_lane_graph",
		is_instance_valid(ambient) and ambient.network.edges.size()>0 and
		ambient.network.source_road_count==doc.roads.size())
	check("uses_full_game_hud_and_pause_settings",
		is_instance_valid(main.pause_menu) and is_instance_valid(main.pause_menu.dashboard)
		and main.progression_hud == null and is_instance_valid(main.get_node_or_null("DrivingHUD"))
		and get_first_node_in_group("streetbound_world_map_hud")!=null)
	check("uses_full_vehicle_system_and_camera",is_instance_valid(main.vehicle) and
		main.vehicle.surface_provider==world and is_instance_valid(main.local_split_screen))
	check("custom_map_races_use_normal_authored_gameplay_system",
		main.extra_races.size()==1 and main.extra_races[0].get("definition").name=="Map Race")
	check("no_legacy_map_only_dealers_or_fixed_track_races_spawn",
		main.drag_race==null and main.street_race==null and main.circuit_race==null and
		is_instance_valid(main.dealership_world) and main.dealership_world.sites.is_empty())
	check("test_driver_cannot_modify_real_player_progression",
		not main.vehicle_ownership.persist_enabled)
	check("real_single_player_damage_fuel_police_contracts_present",
		is_instance_valid(main.vehicle_damage_service) and is_instance_valid(main.police_pursuit)
		and is_instance_valid(main.driving_contracts) and not main.vehicle_damage_service.persist_enabled)
	var entry: Dictionary=Catalog.find_by_id(saved_model.active_id)
	var expected:=Catalog.make_configuration(entry)
	saved_model.apply_car_upgrades(expected,saved_model.active_id)
	var actual: VehicleConfig=main.vehicle.config
	check("test_drive_restores_real_car_and_tuning",main.vehicle_ownership.active_id==saved_model.active_id
		and is_equal_approx(actual.mass_kg,expected.mass_kg)
		and is_equal_approx(actual.engine_power_kw,expected.engine_power_kw))
	var body: Sprite2D=main.vehicle.get_node("Art/Sprite")
	check("player_uses_catalog_artwork",ResourceLoader.exists(str(entry.texture),"Texture2D")
		and body.texture!=null and body.texture.resource_path==str(entry.texture))
	var all_traffic_art:=true
	for index in TrafficCar.model_count():
		if TrafficCar.appearance_for(index).is_empty():all_traffic_art=false
	check("real_traffic_artwork_is_available",all_traffic_art)
	var mark: Node=main.authored_map_markers
	check("game_instantiates_all_authored_marker_types",
		is_instance_valid(mark) and mark.markers.size()==7)
	check("traffic_markers_drive_actual_lane_spawner",
		ambient.authored_spawn_sources.size()>=1)
	mark._nearby=mark.nearest_marker()
	check("mission_marker_detects_nearby_race",str(mark._nearby.get("type",""))=="mission")
	mark.activate()
	var mission_race:Node=main.extra_races[0]
	var chooser:Control=mission_race.status_strip.start_panel
	check("mission_opens_actual_race_difficulty_at_grid",mission_race.state=="idle" and chooser.is_visible_in_tree() and chooser.difficulty_block.visible and main.vehicle.global_position.distance_to(Vector2(200,500)*20)<400)
	chooser.difficulty_buttons.hard.pressed.emit()
	chooser.start_button.pressed.emit()
	check("mission_launches_actual_authored_race",
		mission_race.state=="countdown" and mission_race.run_difficulty=="hard" and main.vehicle.global_position.distance_to(Vector2(200,500)*20)<400)
	mission_race.quit_race()
	main.vehicle.global_position=Vector2(500,500)*20
	main.vehicle.linear_velocity=Vector2.ZERO
	mark._nearby=mark.nearest_marker()
	check("nearby_fast_travel_station_detected",str(mark._nearby.get("type",""))=="fast_travel")
	mark.activate()
	check("fast_travel_opens_destination_picker",mark._dialog_open and mark.destinations.get_child_count()==1)
	var before_travel: Vector2=main.vehicle.global_position
	var station_rejection: Dictionary=mark.request_owned_garage_travel("marker-3")
	check("legacy_station_is_not_an_eligible_destination",str(station_rejection.status)=="rejected" and mark._dialog_open and main.vehicle.global_position==before_travel)
	var garage: Dictionary=mark.travel_marker("marker-5")
	var button: Button=mark.destinations.get_child(0) as Button if mark.destinations.get_child_count()>0 else null
	check("legacy_station_picker_selects_only_owned_authored_garage",button!=null and button.text=="Test Garage  /  OWNED" and not button.disabled)
	if button!=null:
		button.pressed.emit()
	check("fast_travel_moves_to_authored_drivable_destination",
		not garage.is_empty() and MarkerRules.contains_interaction(garage,main.vehicle.global_position/20.0)
		and world.surface_at(main.vehicle.global_position).name=="ASPHALT" and main.vehicle.linear_velocity==Vector2.ZERO
		and not paused and not mark._dialog_open and not main.vehicle.garage_ghost)
	mark._nearby=mark.nearest_marker()
	mark._process(.3)
	check("garage_marker_unlocks_actual_owned_car_selector",
		mark._nearby.get("type","")=="garage" and main.get_node("VehicleSelector").remote_garage_allowed)

	# The authored stock uses the real dealership menu without spawning any
	# default Testing Map shop or requiring an artificial forecourt.
	if is_instance_valid(world.living_world):world.living_world.set("seconds",43200.0)
	main.vehicle.global_position=Vector2(950,500)*20
	main.vehicle.linear_velocity=Vector2.ZERO
	mark._nearby=mark.nearest_marker()
	mark.activate()
	check("custom_dealership_marker_opens_real_stock",is_instance_valid(main.dealership_menu) and main.dealership_menu.overlay.visible and main.dealership_menu.cards.size()==1 and str(main.dealership_menu.cards[0].entry.id)==str(Catalog.all()[0].id))
	if is_instance_valid(main.dealership_menu):main.dealership_menu.close_menu()
	check("test_drive_has_clear_return_to_builder",
		main.has_node("TestDriveReturn/ReturnToMapEditor"))
	main.vehicle_damage_service.damage.integrity=42.0
	main.vehicle_damage_service.fuel.remaining=1.0
	check("test_condition_updates_are_memory_only",main.vehicle_damage_service._save_resources())
	main.vehicle_ownership.credit(100)
	main.queue_free()
	await process_frame
	check("real_career_save_unchanged",ownership_before==(FileAccess.get_file_as_bytes(Ownership.SAVE_PATH) if FileAccess.file_exists(Ownership.SAVE_PATH) else PackedByteArray()))
	check("real_vehicle_condition_save_unchanged",resource_before==(FileAccess.get_file_as_bytes(ResourceService.RESOURCE_PATH) if FileAccess.file_exists(ResourceService.RESOURCE_PATH) else PackedByteArray()))
	for key in ["streetbound_test_drive_archive","streetbound_test_drive_map"]:
		if has_meta(key):remove_meta(key)
	for p in [source_path,archive]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	print("FULL GAME CUSTOM TEST DRIVE: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
