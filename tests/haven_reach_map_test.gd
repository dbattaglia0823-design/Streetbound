extends SceneTree
## Real published map package validation under an isolated QA profile.
const Publication=preload("res://scripts/world/world_publication.gd")
const Editor=preload("res://scripts/dev/native_map_edit_session.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const Markers=preload("res://scripts/world/authored_marker_rules.gd")
const RaceGrid=preload("res://scripts/world/race_start_grid.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const RobberySession=preload("res://scripts/robbery/robbery_session.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
var failures:=0
func _initialize() -> void:call_deferred("_run")
func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func _run() -> void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var source:=Editor.new()
	check("native_source_editable",source.load_source("res://map-editor/maps/haven-reach.world.json"),source.last_error)
	var manifest: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var candidate:=Publication.resolve_manifest(manifest)
	check("published_candidate_checksum",candidate.get("id","")=="haven-reach.world.json",candidate.get("name",""))
	if not bool(candidate.get("published",false)):quit(1);return
	check("source_snapshot_exact",FileAccess.get_sha256(str(candidate.source))==FileAccess.get_sha256("res://map-editor/maps/haven-reach.world.json"))
	var active_before:=FileAccess.get_sha256(Publication.MANIFEST)
	var identity:Dictionary={"id":candidate.id,"sha256":FileAccess.get_sha256(candidate.archive)}
	check("candidate_network_identity_matches_same_package",Publication.same_network_identity(identity,identity))
	check("candidate_network_identity_differs_from_testing",not Publication.same_network_identity(Publication.network_identity(),identity))
	# Published archive path, same production renderer and complete game scene.
	# Test Drive metadata disables progression writes and online handoffs.
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var before:=Time.get_ticks_msec()
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in range(20):await process_frame
	var world:Node=main.get("ground")
	check("full_game_loads_published_candidate",is_instance_valid(world) and world.initialization_complete and world.data.editor_world_id==candidate.id and main.published_game_world,Time.get_ticks_msec()-before)
	if not is_instance_valid(world) or not world.initialization_complete:quit(1);return
	check("real_player_and_isolated_progression",is_instance_valid(main.vehicle) and not main.vehicle_ownership.persist_enabled)
	check("concrete_service_road_retains_paved_contact",world.data.roads.any(func(r:Dictionary)->bool:return r.surface=="CONCRETE"))
	check("compiled_roads_and_junction_renderer",world.data.roads.size()==source.doc.roads.size() and world.data.roads.size()>=61 and world.data.junctions.size()>=90 and world._junction_polygons.size()==world.data.junctions.size())
	check("release_runtime_health",bool(world.archive_audit.get("compatible",false)),world.archive_audit.get("status",""))
	var urban_traffic:Node=world.get_node_or_null("AmbientTraffic")
	check("ambient_lane_graph",is_instance_valid(urban_traffic) and urban_traffic.network.edges.size()>80,urban_traffic.network.edges.size() if is_instance_valid(urban_traffic) else 0)
	var new_buildings:=0
	var new_walks:=0
	var valid_infill:=true
	for prop in world.data.props:
		var prop_identity:=str(prop.get("authoring_id",""))
		if prop_identity.begins_with("prop-city-infill-"):
			new_buildings+=1
			valid_infill=valid_infill and bool(prop.get("solid",false)) and str(prop.get("kind",""))=="building"
		elif prop_identity.begins_with("prop-city-walk-"):
			new_walks+=1
			valid_infill=valid_infill and not bool(prop.get("solid",true))
	var source_buildings:int=source.doc.props.filter(func(p):return str(p.id).begins_with("prop-city-infill-")).size()
	var source_walks:int=source.doc.props.filter(func(p):return str(p.id).begins_with("prop-city-walk-")).size()
	check("published_dense_city_original_buildings_and_walks",valid_infill and new_buildings==source_buildings and new_walks==source_walks and new_buildings>=125 and new_walks>=99,[new_buildings,new_walks])
	check("normal_gameplay_services",is_instance_valid(main.driving_contracts) and is_instance_valid(main.police_pursuit) and is_instance_valid(main.vehicle_damage_service))
	check("all_authored_markers_valid",Markers.valid_links(world.data.editor_game_markers,world.data.editor_races,world.data.editor_dealerships),world.data.editor_game_markers.size())
	check("all_authored_races_available",main.extra_races.size()==source.doc.races.size(),main.extra_races.size())
	var marker_index:Dictionary={}
	for m in world.data.editor_game_markers:marker_index[str(m.id)]=m
	var planner:=Planner.new()
	var roadnet:=Network.new()
	roadnet.build(world.data,true,false,true)
	planner.setup(roadnet,world.data)
	for race in world.data.editor_races:
		var route_m:=0.0
		var straight_m:=0.0
		var worst_access:=0.0
		var connected:=true
		var points:Array=race.points
		var count:int=points.size() if str(race.mode)=="circuit" else points.size()-1
		for i in count:
			var a:=Vector2(points[i].x,points[i].y)
			var b:=Vector2(points[(i+1)%points.size()].x,points[(i+1)%points.size()].y)
			straight_m+=a.distance_to(b)
			var a_layer:=ObjectiveLayer.point_layer(points[i])
			var b_layer:=ObjectiveLayer.point_layer(points[(i+1)%points.size()])
			var planned:Dictionary=planner.plan(a,b,(b-a).normalized(),"","",a_layer,b_layer)
			if a_layer!=0 and not ObjectiveLayer.supported(world,a,a_layer):connected=false
			if planned.is_empty():connected=false;continue
			if a_layer==-1 and b_layer==-1:
				for raw_edge in planned.edges:
					var edge:Dictionary=roadnet.edges[int(raw_edge)]
					if absf(float(edge.start_height_m)+6.0)>.05 or absf(float(edge.end_height_m)+6.0)>.05:connected=false
					if str(race.id)=="race-hr-blackline-cup" and (int(edge.road)!=56 or int(edge.direction)!=1):connected=false
					if str(race.id)=="race-hr-blackline-tunnel" and int(edge.road)!=46:connected=false
			route_m+=float(planned.length_m)
			worst_access=maxf(worst_access,maxf(float(planned.start_access_distance_m),float(planned.access_distance_m)))
		var route_ratio_limit:=1.25 if str(race.id).begins_with("race-hr-blackline") and ObjectiveLayer.point_layer(points[0])==-1 else 2.3
		check("directed_race_route_"+str(race.id),connected and worst_access<=25 and route_m>100 and route_m/straight_m<route_ratio_limit,
			"route=%.1fm direct=%.1fm worst-access=%.1fm"%[route_m,straight_m,worst_access])
	var tiers:Dictionary={}
	for m in world.data.editor_game_markers:
		var props:Dictionary=m.get("properties",{})
		for offer in props.get("offers",[]):
			var end:Dictionary=marker_index[offer.destination_marker_id]
			var planned:=planner.plan(Vector2(m.x,m.y),Vector2(end.x,end.y))
			check("contract_directed_route_"+str(offer.id),not planned.is_empty(),planned.get("length_m",0))
			if str(offer.kind)!="robbery":continue
			check("authored_robbery_eligible_for_shared_coop_catalog_"+str(offer.id),ContractRules.valid_offer(offer,m,marker_index))
			var game:=RobberySession.new()
			var max_cash:=int(ContractRules.configured_reward("robbery",offer).cash)
			check("robbery_minigame_initializes_"+str(offer.id),RobberySession.supports(offer) and game.begin(offer,max_cash,42,1.0,850) and game.stations.size()>0)
			if offer.has("robbery_tier"):tiers[str(game.tier)]=true
			for robbery in ContractRules.robbery_target_ids(offer):
				var target:Dictionary=marker_index[robbery]
				var outward:=planner.plan(Vector2(m.x,m.y),Vector2(target.x,target.y))
				var escape:=planner.plan(Vector2(target.x,target.y),Vector2(end.x,end.y))
				check("robbery_route_"+str(offer.id)+"_"+str(robbery),not outward.is_empty() and not escape.is_empty())
	check("all_five_stock_robbery_minigame_tiers",tiers.size()==5,tiers)
	# The covered highway connects from either true portal. GPS must not
	# substitute a surface path at the same XY for a negative-layer target.
	var inbound:=planner.plan(Vector2(2130,720),Vector2(2480,720),Vector2.RIGHT,"Blackline West Approach","Blackline Through Tunnel",0,-1)
	var outbound:=planner.plan(Vector2(2480,720),Vector2(2790,780),Vector2.RIGHT,"Blackline Through Tunnel","Blackline East Avenue",-1,0)
	check("directed_route_enters_west_portal",not inbound.is_empty(),inbound.get("length_m",0))
	check("directed_route_leaves_east_portal",not outbound.is_empty(),outbound.get("length_m",0))
	check("tunnel_has_two_real_terrain_cuts",world.data.get("terrain_cuts",[]).size()==2 and world.tunnel_portals.size()==2,world.tunnel_portals)
	check("covered_tunnel_pavement_is_layer_specific",ObjectiveLayer.supported(world,Vector2(2350,720),-1) and world.elevation_at(Vector2(2350,720)*20,-1,0).is_empty())
	for sample in [[Vector2(500,950),"ASPHALT"],[Vector2(400,330),"GRAVEL"],[Vector2(1510,65),"DIRT"],[Vector2(800,1580),"ASPHALT"],[Vector2(1600,1615),"SAND"]]:
		var road:Dictionary=world.surface_at(sample[0]*20.0)
		check("real_surface_"+str(sample[1]),str(road.name)==str(sample[1]),road.name)
	for p in [Vector2(500,950),Vector2(1600,650),Vector2(690,1450),Vector2(1400,135),Vector2(1600,1615)]:
		world.stream_at(p*20)
		await process_frame
	check("streaming_chunks_no_failures",world.failed_chunks.is_empty(),world.failed_chunks)
	# Stage and quit the actual starter race. No reward, save, real network
	# connection, or shortcut through the race state machine.
	var rookie:Node
	for race in main.extra_races:
		if str(race.definition.id)=="race-hr-rookie":rookie=race;break
	if is_instance_valid(rookie):
		RaceGrid.teleport(main.vehicle,RaceGrid.player_slot(rookie.definition))
		world.stream_at(main.vehicle.global_position)
		check("starter_grid_can_stage",rookie.can_stage(),rookie._lock_reason())
		check("starter_race_spawns_actual_rivals",rookie.start_race() and rookie.rivals.size()==2,rookie.rivals.size())
		check("starter_race_ends_cleanly",rookie.quit_race() and rookie.rivals.is_empty())
	else:check("starter_race_found",false)

	# Exercise the actual career-lock, grade-specific grid and rival setup.
	# The isolated profile can inject earned XP/rep in memory; never save.
	main.vehicle_ownership.player_xp=100000
	main.vehicle_ownership.car_xp[main.vehicle_ownership.active_id]=100000
	main.vehicle_ownership.underground_reputation=5
	var underground_race:Node
	for race in main.extra_races:
		if str(race.definition.id)=="race-hr-blackline-cup":underground_race=race;break
	if is_instance_valid(underground_race):
		var slot:=RaceGrid.player_slot(underground_race.definition)
		RaceGrid.teleport(main.vehicle,slot)
		main.vehicle.reconcile_road_contact(-1,0.0)
		world.stream_at(main.vehicle.global_position)
		check("underground_race_rejects_surface_car_at_same_xy",not underground_race.can_stage())
		var grate:=ObjectiveLayer.contact(world,RaceGrid.point(slot),-1)
		check("underground_grid_has_real_negative_pavement",not grate.is_empty())
		if not grate.is_empty():
			check("correct_grade_contact_is_accepted",main.vehicle.reconcile_road_contact(int(grate.road),-6.0))
			check("underground_race_stages_actual_rivals_at_layer_minus_one",underground_race.start_race() and underground_race.rivals.size()==3 and underground_race.rivals.all(func(c:VehicleController2D)->bool:return c.road_layer==-1),underground_race.result)
			check("underground_race_player_remains_below_ground",main.vehicle.road_layer==-1)
			check("underground_race_quits_without_rewards",underground_race.quit_race())
	else:check("underground_race_found",false)

	# Stock convenience tier is the always-available starter robbery. Use
	# a real catalog vehicle if the initial car lacks its seats/cargo.
	var contact:Dictionary=marker_index["marker-campaign-robbery-contact"]
	var offer:Dictionary=contact.properties.offers[0]
	if main.vehicle.config.seating_capacity<2 or main.vehicle.config.cargo_capacity_kg<25:
		Catalog.select(main.vehicle,Catalog.find_by_id("ford-focus"))
	main.vehicle.global_position=Vector2(contact.x,contact.y)*20
	main.vehicle.linear_velocity=Vector2.ZERO
	main.vehicle.reconcile_road_contact(-1,0.0)
	main.vehicle.reset_physics_interpolation()
	world.stream_at(main.vehicle.global_position)
	var job:Dictionary=main.driving_contracts.try_start_offer(contact,offer)
	check("actual_blackline_fixer_starts_stock_robbery",job.get("result","")=="started",job)
	if job.get("result","")=="started":
		var target:Dictionary=main.driving_contracts.robbery_target
		check("stock_job_picks_real_authored_target",ContractRules.robbery_target_ids(offer).has(str(target.id)))
		main.vehicle.global_position=Vector2(target.x,target.y)*20
		main.vehicle.linear_velocity=Vector2.ZERO
		main.vehicle.reset_physics_interpolation()
		world.stream_at(main.vehicle.global_position)
		main.driving_contracts._physics_process(1.0/120.0)
		check("actual_contract_arrival_opens_interactive_minigame",main.driving_contracts.stage=="minigame" and is_instance_valid(main.driving_contracts.robbery_popup),main.driving_contracts.stage)
		main.driving_contracts.abandon()
		check("test_contract_abandoned_without_payout",main.driving_contracts.active.is_empty())
	# Candidate Test Drive is intentionally not allowed to edit a stale
	# production pointer. Check the authoritative source/index relationship;
	# the separate catalog test exercises the real Testing -> bundled
	# Haven Reach draft editor path without bypassing the editor safeguard.
	var aligned:=true
	for i in range(source.doc.roads.size()):
		var row:Dictionary=source.doc.roads[i]
		var actual:Dictionary=world.data.roads[i]
		if source.source_road_id_for_runtime(i)!=str(row.id) or int(actual.id)!=i or str(actual.name)!=str(row.name):
			aligned=false;break
	check("source_road_index_identity",aligned and source.doc.roads.size()==world.data.roads.size() and source.doc.roads.size()>=61,source.doc.roads.size())
	check("active_pointer_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==active_before)
	print("HAVEN REACH MAP: %s"%["PASS" if failures==0 else "FAIL (%d)"%failures])
	quit(0 if failures==0 else 1)
