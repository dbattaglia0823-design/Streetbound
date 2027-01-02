extends SceneTree
## Geometry routing is checked independently of rendering and the real game.
const Network = preload("res://scripts/world/traffic_network.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Authored=preload("res://scripts/world/authored_race.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, good: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if good else "FAIL",label,detail])
	if not good:failures.append(label)

func synthetic() -> Dictionary:
	var roads := [
		{"name":"East-West","start":"a","end":"b","kind":"local",
		 "surface":"ASPHALT","width":9.0,"lanes":2,
		 "points":[[100.0,300.0],[500.0,300.0]]},
		{"name":"North-South","start":"c","end":"d","kind":"arterial",
		 "surface":"ASPHALT","width":12.0,"lanes":2,
		 "points":[[300.0,100.0],[300.0,500.0]]},
		{"name":"No paved gravel crossing","start":"e","end":"f",
		 "kind":"gravel","surface":"GRAVEL","width":6.0,"lanes":1,
		 "points":[[100.0,350.0],[500.0,350.0]]}
	]
	var arms := []
	for road_id in 2:
		for side in [-1,1]:
			arms.append({"road":road_id,"side":side,
				"station":180.0 if side==-1 else 220.0,
				"control":"stop","direction":[1,0],
				"p":[300.0,300.0]})
	var junctions := [{
		"p":[300.0,300.0],"approaches":arms,"control":"all_way_stop",
		"roads":[0,1],"kind":"crossroads"
	}]
	return {"roads":roads,"junctions":junctions}


func run() -> void:
	var toggled:=synthetic()
	toggled.roads[0]["traffic_enabled"]=false
	toggled.roads[2]["traffic_enabled"]=true
	var restricted=Network.new()
	restricted.build(toggled)
	check("disabled_road_has_no_ambient_lanes",restricted.edges.all(func(edge: Dictionary)->bool:return int(edge.road)!=0))
	check("explicit_gravel_traffic_generates_lanes",restricted.edges.any(func(edge: Dictionary)->bool:return int(edge.road)==2))
	restricted.build(toggled,true)
	check("disabled_road_remains_navigable",restricted.edges.any(func(edge: Dictionary)->bool:return int(edge.road)==0 and not bool(edge.connector)))
	var network=Network.new()
	network.build(synthetic())
	check("source_roads_indexed",network.source_road_count==3,network.source_road_count)
	check("paved_lane_edges_generated",network.edges.size()>=8,network.edges.size())
	check("turning_connectors_exist",network.connector_count>=5,network.connector_count)
	var has_left := false
	var has_right := false
	var has_straight := false
	var stop_control := false
	var no_gravel := true
	var directions := {}
	for edge in network.edges:
		if int(edge.road)==2:no_gravel=false
		if not bool(edge.connector):
			if int(edge.road)==0:
				directions[int(edge.direction)]=edge
		else:
			if str(edge.turn)=="left":has_left=true
			if str(edge.turn)=="right":has_right=true
			if str(edge.turn)=="straight":has_straight=true
			if str(edge.control)=="stop":stop_control=true
	check("right_hand_two_way_lanes",directions.has(1) and directions.has(-1))
	if directions.has(1) and directions.has(-1):
		var forward: PackedVector2Array=directions[1].points
		var backward: PackedVector2Array=directions[-1].points
		check("forward_lane_right_of_centerline",forward[0].y>300.0*20.0,forward[0].y)
		check("reverse_lane_uses_other_side",backward[0].y<300.0*20.0,backward[0].y)
	check("junction_turn_options_exist",has_left and has_right and has_straight,
		[has_left,has_right,has_straight])
	check("all_way_stop_causes_stop_turns",stop_control)
	check("gravel_has_no_paved_traffic_connections",no_gravel)
	var sample: Dictionary=network.point_on_edge(0,100.0)
	check("sample_in_world_pixels",sample.position.length()>1000.0,sample.position)
	check("road_spatial_candidates_usable",not network.nearby_edges(Vector2(300.0,300.0)*20.0).is_empty())
	var main: Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.vehicle.set_physics_process(false)
	var traffic: Node2D=main.ground.get_node_or_null("AmbientTraffic")
	check("ambient_traffic_attached_to_active_world_scene",traffic!=null)
	if traffic!=null:
		traffic.enabled=false
		var probe:=CharacterBody2D.new()
		probe.set_script(load("res://scripts/world/traffic_car.gd"))
		traffic.add_child(probe)
		check("traffic_absolute_draw_height_matches_player",not probe.z_as_relative and probe.z_index==main.vehicle.z_index)
		probe.set_lane_grade(main.ground,0,6.0,true)
		check("traffic_elevated_draw_height_matches_player_band",probe.z_index==main.vehicle.z_index+16)
		probe.set_lane_grade(main.ground,0,0.0,false)
		check("traffic_returns_to_player_draw_height",probe.z_index==main.vehicle.z_index)
		probe.free()
		check("live_world_has_routes",traffic.network.edges.size()>40,
			traffic.network.edges.size())
		check("live_world_intersections_linked",traffic.network.connector_count>10,
			traffic.network.connector_count)
		check_live_lane_sides(traffic)
		check("traffic_bounded",traffic.maximum_vehicles<=20 and traffic.agents.size()<=20)
		check("cosmetic_traffic_not_mixed_into_player_physics",
			not traffic.get_node_or_null("TrafficBody"))
	# The numeric alley identities and corridor coordinates belong to the
	# immutable original Testing Map, not every later version of that map.
	main.queue_free()
	await process_frame
	var fixture_path:=preload("res://scripts/world/world_publication.gd").DEFAULT_ARCHIVE
	set_meta("streetbound_test_drive_archive",fixture_path)
	var fixture:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(fixture)
	await physics_frame
	fixture.vehicle.set_physics_process(false)
	check("legacy_overlapping_alley_fixture_loaded",fixture.ground.loaded_archive_path==fixture_path and fixture.ground.data.roads.size()==29)
	if fixture.ground.loaded_archive_path==fixture_path:
		var fixture_traffic:Node=fixture.ground.get_node_or_null("AmbientTraffic")
		if fixture_traffic!=null:fixture_traffic.enabled=false
		await test_overlapping_access(fixture)
	remove_meta("streetbound_test_drive_archive")
	print("TRAFFIC NETWORK: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func check_live_lane_sides(traffic: Node2D) -> void:
	var wrong_side: Array[int] = []
	var checked := 0
	for edge in traffic.network.edges:
		if bool(edge.connector):continue
		checked+=1
		var sample: Dictionary = traffic.network.point_on_edge(int(edge.id),float(edge.length_px)*0.5)
		var position_px: Vector2 = sample.position
		var raw: Array = traffic.world.data.roads[int(edge.road)].points
		var nearest_distance := INF
		var signed_side := 0.0
		for i in range(1,raw.size()):
			var a := Vector2(float(raw[i-1][0]),float(raw[i-1][1]))*20.0
			var b := Vector2(float(raw[i][0]),float(raw[i][1]))*20.0
			if a.distance_squared_to(b)<0.01:continue
			var closest := Geometry2D.get_closest_point_to_segment(position_px,a,b)
			var distance_px := closest.distance_squared_to(position_px)
			if distance_px<nearest_distance:
				nearest_distance=distance_px
				# Positive cross product means screen-right, in both travel directions.
				signed_side=((b-a).normalized()*int(edge.direction)).cross(position_px-closest)
		if signed_side<=0.1:wrong_side.append(int(edge.id))
	check("every_live_road_lane_keeps_right_including_curves",checked>0 and wrong_side.is_empty(),
		{"checked":checked,"wrong_side":wrong_side})


## Real Testing Map has two overlapping alley access mouths at xâ‰ˆ495m.
## The prior graph sent a 62m through leg on an 879m/923m detour.
func test_overlapping_access(main:Node)->void:
	var archive:Dictionary=main.ground.data
	var original:=JSON.stringify(archive.junctions)
	var graph:=Network.new()
	graph.build(archive,true,false,true)
	var planner:=Planner.new();planner.setup(graph,archive)
	var forward:=planner.plan(Vector2(465,584),Vector2(527,584),Vector2.RIGHT)
	var reverse:=planner.plan(Vector2(527,577),Vector2(465,577),Vector2.LEFT)
	for route in [forward,reverse]:
		check("overlapping_alley_access_keeps_main_lane_continuous",absf(float(route.get("length_m",INF))-62.0)<1.0 and route.get("edges",[]).all(func(id:Variant)->bool:return int(graph.edges[int(id)].road)==0),route.get("length_m"))
	var full_forward:=planner.plan(Vector2(345,580.5),Vector2(609,581),Vector2.RIGHT)
	var full_reverse:=planner.plan(Vector2(609,581),Vector2(345,580.5),Vector2.LEFT)
	for route in [full_forward,full_reverse]:
		check("actual_reported_main_corridor_does_not_detour",absf(float(route.get("length_m",INF))-264.0)<2.0 and route.get("edges",[]).size()>5 and route.edges.all(func(id:Variant)->bool:return int(graph.edges[int(id)].road)==0),route.get("length_m"))
	check("routing_normalization_does_not_mutate_archive",original==JSON.stringify(archive.junctions))
	var south:=planner.plan(Vector2(465,584),Vector2(493,616),Vector2.DOWN)
	var north:=planner.plan(Vector2(527,577),Vector2(496,530),Vector2.UP)
	check("legitimate_south_alley_access_remains",not south.is_empty() and int(graph.edges[int(south.edges[-1])].road)==28,south.get("length_m"))
	check("legitimate_north_alley_access_remains",not north.is_empty() and int(graph.edges[int(north.edges[-1])].road)==14,north.get("length_m"))
	var police:=Network.new();police.build(archive,false,true)
	var police_plan:=Planner.new();police_plan.setup(police,archive)
	var police_leg:=police_plan.plan(Vector2(465,584),Vector2(527,584),Vector2.RIGHT)
	check("police_routes_same_physical_continuity",absf(float(police_leg.get("length_m",INF))-62.0)<1.0,police_leg.get("length_m"))
	if full_forward.is_empty():return
	# The actual race navigation and stock physical driver consume this
	# same graph in single player and multiplayer event specifications.
	var race:=Authored.new()
	race.world=main.ground;race.network=graph
	race.definition={"mode":"sprint","points":[{"x":345.0,"y":580.5,"road_layer":0},{"x":609.0,"y":581.0,"road_layer":0}],"checkpoint_radius":6.0}
	race.checkpoints=PackedVector2Array([Vector2(345,580.5),Vector2(609,581)])
	race.navigation=Navigation.new()
	check("authored_race_uses_direct_verified_route",race._prepare_guidance() and absf(race.navigation.length_m-264.0)<2.0,race.navigation.length_m)
	var guide:RefCounted=race.navigation
	var car:VehicleController2D=Vehicle.instantiate()
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.surface_provider=main.ground;car.external_input=true
	main.ground.add_child(car)
	Grid.teleport(car,Grid.pose(guide.points_m[0],Vector2.RIGHT))
	main.vehicle.global_position=Vector2(478,610)*20.0
	main.ground.stream_at(car.global_position)
	await physics_frame
	var driver:=Driver.new();driver.reaction_seconds=0.0
	driver.cruise_speed_mps=20.0;driver.pace=.85;driver.throttle_limit=.8
	root.add_child(driver);driver.setup_navigation(car,guide);driver.launch()
	race.rivals.append(car)
	race.rival_progress.append({"next":1,"lap":1,"armed":true,"previous":car.global_position/20.0,"finished":-1.0})
	var reached:=false
	var max_deviation:=0.0
	var contacts:=0
	for frame in 3600:
		await physics_frame
		var pos:=car.global_position/20.0
		max_deviation=maxf(max_deviation,pos.distance_to(guide.point_at(guide.station_at(pos))))
		contacts+=car.get_slide_collision_count()
		race.elapsed=float(frame)/120.0
		race._update_rivals()
		if float(race.rival_progress[0].finished)>=0.0:reached=true;break
		if pos.x<330.0 or pos.x>620.0:break
	check("real_race_ai_drives_through_overlapping_main_gate",reached and max_deviation<3.0 and contacts==0,{"position":car.global_position/20.0,"deviation_m":max_deviation,"contacts":contacts})
	driver.stop();driver.queue_free();race.rivals.clear();race.free();car.queue_free()
