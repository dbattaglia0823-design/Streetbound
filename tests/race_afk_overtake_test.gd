extends "res://tests/crown_harbor_map_test.gd"
## Real authored rivals use the player's physical stationary body; no position
## or velocity edits after GO. Also verify exact route-projection parity.
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const VehicleScene=preload("res://scenes/vehicle.tscn")
const Passing=preload("res://scripts/world/race_traffic_overtaking.gd")

func reference_projection(driver:Node,point:Vector2)->PackedFloat64Array:
	var global_error:=INF;var global_station:=0.0
	var local_error:=INF;var local_station:=0.0
	var total:float=driver.stations[-1]
	var reference:float=fposmod(driver.last_station_px,total) if driver.loop_route and total>0.0 else driver.last_station_px
	for i in range(1,driver.route.size()):
		var section:Vector2=driver.route[i]-driver.route[i-1];var squared:=section.length_squared()
		if squared<.01:continue
		var t:=clampf((point-driver.route[i-1]).dot(section)/squared,0.0,1.0)
		var error:=point.distance_squared_to(driver.route[i-1]+section*t)
		var station:=lerpf(driver.stations[i-1],driver.stations[i],t)
		if error<global_error:global_error=error;global_station=station
		if not driver._projection_initialized:continue
		var delta:=station-reference
		if driver.loop_route and total>0.0:delta=wrapf(delta,-total*.5,total*.5)
		if delta>=-24.0*PPM and delta<=95.0*PPM and error<local_error:local_error=error;local_station=station
	if local_error<=pow(24.0*PPM,2.0):return PackedFloat64Array([local_station,0.0])
	return PackedFloat64Array([global_station,1.0 if driver._projection_initialized else 0.0])

func projection_parity(guide:RefCounted)->void:
	var driver:=Driver.new();driver.setup_navigation(car,guide)
	var rng:=RandomNumberGenerator.new();rng.seed=61027
	var mismatch:=0;var max_delta:=0.0;var reference_us:=0;var candidate_us:=0
	for i in 1500:
		var total:float=driver.stations[-1]
		driver.last_station_px=rng.randf_range(0,total)
		if i%5==0:driver.last_station_px=float(i%3)*.2
		elif i%7==0:driver.last_station_px=total-1.0
		driver._projection_initialized=i%11!=0
		var point:Vector2=driver._point_at(driver.last_station_px+rng.randf_range(-140,140)*PPM)+Vector2(rng.randf_range(-20,20),rng.randf_range(-20,20))*PPM
		if i%19==0:point+=Vector2(250,250)*PPM
		var stamp:=Time.get_ticks_usec()
		var expected:=reference_projection(driver,point)
		reference_us+=Time.get_ticks_usec()-stamp;stamp=Time.get_ticks_usec()
		var actual:=driver._nearest_station(point)
		candidate_us+=Time.get_ticks_usec()-stamp
		max_delta=maxf(max_delta,absf(expected[0]-actual))
		if absf(expected[0]-actual)>1e-8 or driver._projection_reset!=(expected[1]>.5):mismatch+=1
	check("bounded_projection_exact_previous_results_across_wrap_and_displacement",mismatch==0,[mismatch,max_delta,"reference_us",reference_us,"bounded_us",candidate_us,"route_segments",driver.route.size()-1])
	driver.free()

func physical_grade_probe(guide:RefCounted,traffic:Node)->void:
	var deck:=-1
	for i in world.data.roads.size():
		if str(world.data.roads[i].name).contains("figure-eight overpass"):deck=i;break
	var at:=Vector2(3095,1400)
	car.set_physics_process(false);car.global_position=at*PPM;car.reconcile_road_contact(-1,0.0)
	world.stream_at(car.global_position);await frames(4)
	var body:=VehicleScene.instantiate() as VehicleController2D
	body.surface_provider=world;body.external_input=true;game.add_child(body);body.set_physics_process(false)
	body.global_position=at*PPM;body.add_to_group("race_participant")
	if not check("actual_crossing_deck_contact",deck>=0 and body.reconcile_road_contact(deck,6.0),[deck,body.elevation_m]):body.queue_free();return
	var tactical:=Passing.new()
	tactical.setup(car,world,traffic,guide);tactical.flexible_course=true
	var station:float=guide.station_at(at)
	var upper:Array=tactical._traffic_obstacles(station,90.0)
	check("same_XY_real_bridge_car_not_ground_obstacle",not upper.any(func(row):return int(row.id)==body.get_instance_id()),upper)
	body.reconcile_road_contact(-1,0.0)
	var ground:Array=tactical._traffic_obstacles(station,90.0)
	check("same_XY_real_ground_car_detected_as_obstacle",ground.any(func(row):return int(row.id)==body.get_instance_id()),ground)
	body.remove_from_group("race_participant");body.queue_free();await frames(3)


func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		if str(row.id)==MapId:candidate=row
	original[str(candidate.archive)]=signature(str(candidate.archive))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("real_Crown_native_loaded",world.initialization_complete and str(world.data.editor_world_id)==MapId):finish();return
	game.vehicle_ownership.persist_enabled=false;game.vehicle_damage_service.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	game.police_pursuit.set_physics_process(false);world.set_rain_intensity(0.0)
	var wallet:VehicleOwnership=game.vehicle_ownership;wallet.player_xp=10000000;wallet.car_xp["acura-integra"]=10000000;wallet.active_id="acura-integra";wallet.underground_reputation=1000
	Catalog.select(car,Catalog.find_by_id("acura-integra"))
	var race:Node
	for entry in game.extra_races:
		if str(entry.definition.id)=="race-ch-crown-grand-prix":race=entry
	if not check("actual_Crown_Grand_Prix",is_instance_valid(race)):finish();return
	Grid.teleport(car,Grid.player_slot(race.definition));car.reconcile_road_contact(-1,0.0)
	world.stream_at(car.global_position);await frames(12)
	car.external_input=true;car.command=Vector4(0,1,0,1)
	# Author the intended test grid before staging. Production now captures
	# each exact slot for the entire countdown; repositioning a held car
	# after start would be correctly undone by the next physics tick.
	var args:=OS.get_cmdline_user_args()
	var crowded:bool="--crowded" in args
	var blocked:bool="--blocked" in args
	var blockers:Array[VehicleController2D]=[]
	if not crowded:
		if not check("actual_route_for_AFK_grid",race._prepare_guidance()):finish();return
		var station:float=race.navigation.station_at(car.global_position/PPM)
		var direction:Vector2=(race.navigation.point_at(station+2)-race.navigation.point_at(station-2)).normalized()
		race.definition=race.definition.duplicate(true)
		race.definition.enemy_starts=[Grid.pose(car.global_position/PPM-direction*25.0,direction)]
	if not check("actual_race_staged",race.can_stage() and race.start_race(),race._lock_reason()):finish();return
	projection_parity(race.navigation)
	var mixed_guide:RefCounted
	for east in game.extra_races:
		if str(east.definition.id)=="race-ch-east-figure-eight":
			check("real_mixed_grade_figure_eight_guidance",east._prepare_guidance())
			if east.navigation!=null:
				mixed_guide=east.navigation
				projection_parity(east.navigation)
			break
	if not crowded:
		var rival:VehicleController2D=race.rivals[0]
		var direction:=Vector2.UP.rotated(rival.rotation)
		var gap:=rival.global_position.distance_to(car.global_position)/PPM
		if not check("actual_AFK_grid_held_25m_behind",race.rivals.size()==1 and rival.race_grid_owned_by(race) and absf(gap-25.0)<.1,gap):finish();return
		if blocked:
			for side in [-9.6,-6.4,-3.2,3.2,6.4,9.6]:
				var position:Vector2=car.global_position+direction.orthogonal()*float(side)*PPM
				if world.surface_at(position).name!="ASPHALT":continue
				var body:=VehicleScene.instantiate() as VehicleController2D
				body.external_input=true;body.surface_provider=world;game.add_child(body)
				body.set_physics_process(false)
				body.global_position=position
				body.rotation=rival.rotation;body.add_to_group("race_participant")
				check("blocking_side_vehicle_on_real_pavement",world.surface_at(body.global_position).name=="ASPHALT",body.global_position/PPM)
				blockers.append(body)
			check("real_full_width_fixture_has_multiple_physical_blockers",blockers.size()>=4, blockers.size())
		await frames(3)
	var impacts:Dictionary={};var peak:Dictionary={};var passed:Dictionary={};var outside:Dictionary={}
	for rival in race.rivals:
		var id:int=rival.get_instance_id();impacts[id]=0;peak[id]=0;passed[id]=0;outside[id]=0
		rival.crash_contact.connect(func(_speed:float,_point:Vector2,_normal:Vector2,_prior:Vector2):impacts[id]+=1)
	var grid_positions:Array[Vector2]=[]
	for rival in race.rivals:grid_positions.append(rival.global_position)
	var held:=true
	for i in 800:
		if race.state=="running":break
		for j in race.rivals.size():
			held=held and race.rivals[j].race_grid_owned_by(race) and race.rivals[j].global_position.distance_to(grid_positions[j])<.01
		await physics_frame
	if not check("real_countdown",held and race.state=="running" and race.rivals.all(func(r):return not r.race_grid_locked()),race.state):finish();return
	var start:=car.global_position
	var tactical:RefCounted=race.rival_drivers[0].traffic_planner
	if tactical.has_method("_same_physical_grade"):
		check("actual_ground_competitor_grade_eligible",tactical._same_physical_grade(car.elevation_m,car.road_contact_id()))
		check("overpass_and_tunnel_vehicles_not_ground_blockers",not tactical._same_physical_grade(6.0,-1) and not tactical._same_physical_grade(-6.0,-1))
	var ticks:=0;var reverse_ticks:=0;var min_gap:=INF
	for i in 120*(15 if blocked or crowded else 35):
		await physics_frame;ticks=i+1
		for j in race.rivals.size():
			var rival:VehicleController2D=race.rivals[j];var id:=rival.get_instance_id()
			peak[id]=maxi(peak[id],int(race.rival_progress[j].next))
			passed[id]=race.rival_drivers[j].traffic_planner.passed_count
			if rival.surface not in ["ASPHALT","TRACK"]:outside[id]+=1
			if rival.reversing:reverse_ticks+=1
			min_gap=minf(min_gap,rival.global_position.distance_to(start)/PPM)
		if race.state!="running":break
		if peak.values().all(func(g):return int(g)>=4):break
	var moved:=car.global_position.distance_to(start)/PPM
	check("AFK_player_remained_stationary",moved<.25,moved)
	if not crowded and not blocked:
		check("physical_rival_progress_around_AFK_player",peak.values().all(func(g):return int(g)>=4) and passed.values().all(func(n):return int(n)>=1),[peak,passed,impacts,outside,ticks])
	elif blocked:
		check("physically_blocked_full_width_waits_without_forcing_pass",peak.values().all(func(g):return int(g)==1) and min_gap>5.5 and race.rivals[0].linear_velocity.length()<.5,[peak,min_gap,race.rivals[0].linear_velocity.length()])
	else:
		check("crowded_grid_stays_on_course_without_reverse",race.state=="running" and reverse_ticks==0,[peak,passed,reverse_ticks,ticks])
	check("queue_does_not_latch_reverse",reverse_ticks==0,reverse_ticks)
	check("no_contact_or_off_track_passing",impacts.values().all(func(n):return int(n)==0) and outside.values().all(func(n):return int(n)==0),[impacts,outside])
	for body in blockers:
		body.remove_from_group("race_participant");body.queue_free()
	race.quit_race()
	if mixed_guide!=null and tactical.has_method("_same_physical_grade"):
		await physical_grade_probe(mixed_guide,traffic)
	print("RACE AFK OVERTAKE: ","PASS" if failures==0 else "FAIL")
	finish()
