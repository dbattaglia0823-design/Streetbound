extends "res://tests/crown_harbor_map_test.gd"
## Full real-player control and authored gate sequence on the mixed-grade
## figure-eight (no post-launch transform/velocity edits). Test each car alone
## so a rival collision cannot hide a track or planner flaw.
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const OnlineRace=preload("res://scripts/network/online_friend_race.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const LivingRules=preload("res://scripts/world/living_world_rules.gd")
const RACE_ID="race-ch-east-figure-eight"
var race:Node
var impacts:=0
var impact_detail:Dictionary={}

func inspect_figure_eight_route()->bool:
	var rr:Dictionary=race.definition;var gates:Array=rr.points
	var track_ids:Dictionary={}
	for i in world.data.roads.size():
		if str(world.data.roads[i].name).begins_with("Eastern Circuit:"):track_ids[i]=true
	if not check("exact_five_course_sections_with_grade_separation",track_ids.size()==5,track_ids.keys()):return false
	var total:=0.0;var errors:Array=[];var layers:Array=[];var foreign:Array=[]
	for i in gates.size():
		var a:Dictionary=gates[i];var b:Dictionary=gates[(i+1)%gates.size()];var start:=marker_point(a);var end:=marker_point(b)
		var lead:=Objective.point_layer(a);var tail:=Objective.point_layer(b)
		if layers.is_empty() or layers[-1]!=lead:layers.append(lead)
		if not Objective.supported(world,start,lead):errors.append([i,"unsupported gate",start,lead]);continue
		var plan:Dictionary=planner.plan(start,end,(end-start).normalized(),"","",lead,tail)
		if plan.is_empty():errors.append([i,"unroutable leg",lead,tail]);continue
		total+=float(plan.length_m)
		for edge in plan.get("edges",[]):
			var road_id:=int(graph.edges[int(edge)].road)
			if not track_ids.has(road_id):foreign.append([i,road_id,world.data.roads[road_id].name])
		if lead!=tail:print("SUZUKA GRADE PLAN ",i," ",lead,"→",tail," length ",plan.length_m," roads ",plan.get("edges",[]).map(func(id):return world.data.roads[int(graph.edges[int(id)].road)].name))
	var ok:=check("every_ordered_gate_and_legal_grade_aware_circuit_leg",errors.is_empty() and foreign.is_empty() and layers==[0,1,0] and total>2500 and total<3400,[gates.size(),layers,total,errors,foreign])
	var guide_ok:bool=race._grade_route_supported() and race._prepare_guidance()
	var length:float=race.navigation.length_m if guide_ok else 0.0
	return check("actual_singleplayer_guidance_follows_ordered_figure_eight",guide_ok and length>2500 and length<3400 and not race._course_is_ground_only,[length,race.navigation.points_m.size(),race._course_is_ground_only]) and ok

func lap_trial(vehicle_id:String,cruise:float)->void:
	var wallet:VehicleOwnership=game.vehicle_ownership
	wallet.player_xp=100000;wallet.car_xp[vehicle_id]=100000;wallet.active_id=vehicle_id;wallet.underground_reputation=1000
	if not check("select_actual_"+vehicle_id,Catalog.select(car,Catalog.find_by_id(vehicle_id))):return
	var slot:=Grid.player_slot(race.definition)
	Grid.teleport(car,slot);car.reconcile_road_contact(-1,0.0);world.stream_at(car.global_position)
	await frames(10)
	if not check("stage_real_suzuka_"+vehicle_id,race.can_stage() and race.start_race(),race._lock_reason()):return
	if not check("real_authored_rivals_stage_"+vehicle_id,race.rivals.size()==race.definition.enemy_starts.size(),race.rivals.size()):race.quit_race();return
	# Pure isolated one-car lap: original race still requires its 3 laps and
	# actual gate evaluator; remove staged opponents only from the test scene.
	race._clear_rivals();await frames(3)
	car.external_input=true;car.command=Vector4.ZERO;car.set_physics_process(true)
	for i in 800:
		if race.state=="running":break
		await physics_frame
	if not check("real_countdown_completed_"+vehicle_id,race.state=="running",race.state):race.quit_race();return
	var driver:=Driver.new();driver.configure_driver("pro",0);driver.reaction_seconds=0.0;driver.cruise_speed_mps=cruise
	game.add_child(driver);driver.setup_navigation(car,race.navigation);driver.launch()
	var previous:=car.global_position;var previous_z:=car.elevation_m;var previous_gate:int=race.next_checkpoint
	var distance:=0.0;var max_height:=0.0;var max_step:=0.0;var max_speed:=0.0;var gate_count:=0;var wrong_order:=0;var surface:Dictionary={};var layer_trace:Array=[car.road_layer];var road_trace:Dictionary={};var old_impacts:=impacts;var crossing:Array=[];var max_progress_jump:=0.0;var old_station:=0.0
	var elapsed:=0;var stopped_ticks:=0;var passed:=false;var off_expected:=0;var off_samples:Array=[]
	for tick in 60000:
		await physics_frame;elapsed=tick+1
		distance+=previous.distance_to(car.global_position)/PPM;previous=car.global_position
		var h:=car.elevation_m;max_height=maxf(max_height,h);max_step=maxf(max_step,absf(h-previous_z));previous_z=h
		max_speed=maxf(max_speed,car.linear_velocity.length())
		var material:=str(car.surface);surface[material]=int(surface.get(material,0))+1
		if material!="TRACK" and material!="ASPHALT":
			off_expected+=1
			if off_expected%30==1 and off_samples.size()<70:off_samples.append([car.global_position/PPM,race.next_checkpoint,snappedf(car.linear_velocity.length(),.1),material])
		if layer_trace[-1]!=car.road_layer:layer_trace.append(car.road_layer);print("SUZUKA LAYER ",vehicle_id," ",car.road_layer," position ",car.global_position/PPM," height ",h," next_gate ",race.next_checkpoint)
		var at:=car.global_position/PPM
		if at.distance_to(Vector2(3095,1400))<18.0:
			if crossing.is_empty() or crossing[-1]!=car.road_layer:crossing.append(car.road_layer)
		var id:=car.road_contact_id()
		if id>=0:road_trace[id]=true
		if tick>0:
			var station:float=driver.last_station_px/PPM;var jump:=absf(station-old_station)
			if jump<race.navigation.length_m*.8:max_progress_jump=maxf(max_progress_jump,jump)
			old_station=station
		if int(race.next_checkpoint)!=previous_gate:
			var expected:int=(previous_gate+1)%race.checkpoints.size()
			if previous_gate==0:expected=1
			if race.next_checkpoint!=expected:wrong_order+=1
			previous_gate=race.next_checkpoint;gate_count+=1
			if gate_count%10==0:print("SUZUKA GATES ",vehicle_id," ",gate_count," distance ",distance," elapsed ",float(elapsed)/120.0)
		if race.lap>=2:passed=true;break
		if race.state!="running" or impacts>old_impacts:break
		if car.linear_velocity.length()<.5:stopped_ticks+=1
		else:stopped_ticks=0
		if stopped_ticks>600:break
		if tick%600==0:record_stream()
	driver.stop();driver.queue_free();car.command=Vector4.ZERO;car.set_physics_process(false)
	var result:Dictionary={"completed":passed,"gate_count":gate_count,"wrong_order":wrong_order,"layers":layer_trace,"crossing":crossing,"max_height":max_height,"max_height_step":max_step,"max_progress_step_m":max_progress_jump,"distance_m":distance,"time_s":float(elapsed)/120.0,"max_speed_kph":max_speed*3.6,"surfaces":surface,"outside_ticks":off_expected,"off_track_samples":off_samples,"contacts":impacts-old_impacts,"contact":impact_detail,"position":car.global_position/PPM,"next_gate":race.next_checkpoint,"lap":race.lap,"road_ids":road_trace.keys(),"race_state":race.state}
	check("actual_complete_ordered_physical_lap_"+vehicle_id,passed and gate_count==race.checkpoints.size() and wrong_order==0 and impacts==old_impacts and layer_trace==[0,1,0] and crossing==[0,1] and max_height>5.9 and max_step<.25 and max_progress_jump<30.0,result)
	check("physical_lap_stays_entirely_on_pavement_"+vehicle_id,off_expected==0,[off_expected,elapsed,off_samples])
	race.quit_race();await frames(4)

func inspect_relocated_lot_vehicle_clearance()->void:
	# Verify the actual large pickup shape, not only three infinitesimal
	# lane samples. Check every relocated customer property and venue lot.
	var truck:=Catalog.find_by_id("ford-f150")
	if not check("actual_pickup_for_east_parking_sweep",Catalog.select(car,truck)):return
	var collider:CollisionShape2D=car.get_node("CollisionShape2D")
	var count:=0;var clear:=0;var bad:Array=[]
	for prop in world.data.props:
		if str(prop.kind)!="lot":continue
		var id:=str(prop.get("authoring_id",""));var p:=v(prop.p)
		var moved:=id in ["prop-ch-lot-coast-convenience","prop-ch-lot-beach-hotel","prop-ch-lot-east-fuel"] or (id.begins_with("prop-ch-east-v2-") and p.y>920 and p.y<940 and p.x>2700 and p.x<3800)
		if not moved and not id.begins_with("prop-ch-suzuka-"):continue
		count+=1
		var access:Dictionary=prop.get("road_access",{})
		if access.is_empty():bad.append([id,"missing access"]);continue
		var road:=world_point(prop,v(access.road));var entry:=world_point(prop,v(access.entry));var forward:Vector2=(entry-road).normalized()
		if not await load_at(road):bad.append([id,"collision chunk absent"]);continue
		var destination:=entry+forward*3.3;var sample_count:=maxi(1,ceili(road.distance_to(destination)/.5));var ok:=true
		for i in sample_count+1:
			var at:=road.lerp(destination,float(i)/sample_count)
			var query:=PhysicsShapeQueryParameters2D.new();query.shape=collider.shape;query.transform=Transform2D(Grid.angle(Grid.pose(at,forward)),at*PPM);query.collision_mask=1;query.exclude=[car.get_rid()]
			if world.get_world_2d().direct_space_state.intersect_shape(query,32).any(func(hit):return hit.collider is StaticBody2D):ok=false;bad.append([id,at]);break
		if ok:clear+=1
	check("actual_F150_capsule_clears_all_12_relocated_and_4_venue_lot_throats",count==16 and clear==count,[count,clear,bad])

func inspect_dynamic_crown()->void:
	var verified:Array=[]
	for authored in game.extra_races:
		var id:=str(authored.definition.id)
		if not Bonus.valid_race_receipt(Bonus.CROWN_WORLD_ID,id):continue
		var nav:=Navigation.new();nav.setup(authored.preview_course(),str(authored.definition.mode)=="circuit")
		if not OnlineRace.dynamic_event_spec(authored.definition,nav,world).is_empty():verified.append(id)
	check("prior_crown_dynamic_roads_still_eligible",verified.size()==Bonus.policy(Bonus.CROWN_WORLD_ID).get("race_ids",[]).size(),verified)
	var wallet:VehicleOwnership=game.vehicle_ownership;wallet.underground_reputation=1000;wallet.player_xp=10000000
	var truck:=Catalog.find_by_id("ford-f150");wallet.owned[str(truck.id)]=true;wallet.active_id=str(truck.id);Catalog.select(car,truck)
	var contracts:Node=game.driving_contracts;contracts.set_physics_process(false)
	var contact:Dictionary=marker_index.get("marker-crown-market-contact",{});var tested:=false
	for offer in contact.get("properties",{}).get("offers",[]):
		if "marker-crown-coast-convenience" not in Rules.robbery_target_ids(offer):continue
		for slot in 3:
			var seconds:=slot*Rules.ROTATION_SLOT_SECONDS+10
			if bool(Rules.rotation_state(offer,seconds).available):game.living_world.seconds=float(seconds)*LivingRules.RATE;break
		var target:Dictionary=marker_index["marker-crown-coast-convenience"]
		Grid.teleport(car,Grid.pose(marker_point(contact),Vector2.RIGHT));world.stream_at(car.global_position);await frames(12)
		var prepared:Dictionary=contracts._prepare_offer(contact,offer,"standard",false,"");var plan:Dictionary={}
		if prepared.get("result","")=="ready":
			prepared.source.properties.erase("robbery_marker_ids");prepared.source.properties["robbery_marker_id"]="marker-crown-coast-convenience"
			plan=contracts._plan_start(prepared.source,prepared.offer,prepared.crew,false)
		var target_clear:bool=await load_at(marker_point(target)) and clear_slot(Grid.pose(marker_point(target),Vector2.RIGHT))
		tested=check("relocated_dynamic_convenience_remains_real_eligible_site",target_clear and plan.get("result","")=="ready" and str(plan.get("robbery",{}).get("id",""))=="marker-crown-coast-convenience",[target,prepared.get("result",""),plan.get("result","")]);break
	check("relocated_crown_dynamic_site_qualified_without_claiming",tested and contracts.active.is_empty() and wallet.dynamic_event_claims.is_empty())

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("immutable_active_testing_and_exact_suzuka_archive",not candidate.is_empty() and str(Publication.current().name)=="Testing Map" and signature(str(candidate.source))==str(candidate.source_sha256),candidate):finish();return
	source=JSON.parse_string(FileAccess.get_file_as_string(str(candidate.source)))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("actual_native_suzuka_loaded",world.initialization_complete and world.archive_audit.compatible and str(world.data.editor_world_id)==MapId and game.published_game_world):finish();return
	car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic();game.police_pursuit.set_physics_process(false)
	if is_instance_valid(game.get("living_world")):game.living_world.persist=false;game.living_world.set_process(false)
	world.set_rain_intensity(0.0)
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,_prior:Vector2):
		impacts+=1;impact_detail={"speed":speed,"point":point/PPM,"normal":normal,"at":car.global_position/PPM,"height":car.elevation_m,"layer":car.road_layer})
	for marker in world.data.editor_game_markers:marker_index[str(marker.id)]=marker
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	for candidate_race in game.extra_races:
		if str(candidate_race.definition.id)==RACE_ID:race=candidate_race;break
	if not check("actual_authored_suzuka_race_present",is_instance_valid(race)):finish();return
	connected_roads()
	if inspect_figure_eight_route() and "--lots-only" not in OS.get_cmdline_user_args() and "--relocated-only" not in OS.get_cmdline_user_args():
		if "--sports-only" not in OS.get_cmdline_user_args():await lap_trial("acura-integra",19.0)
		if "--compact-only" not in OS.get_cmdline_user_args():await lap_trial("mclaren-570s",32.0)
	if "--lots-only" in OS.get_cmdline_user_args() or "--full-access" in OS.get_cmdline_user_args():
		await inspect_markers()
		await inspect_lots()
		await inspect_relocated_lot_vehicle_clearance()
		await inspect_dynamic_crown()
		await inspect_routes()
	elif "--laps-only" not in OS.get_cmdline_user_args():
		await inspect_relocated_lot_vehicle_clearance()
		await inspect_dynamic_crown()
	check("bounded_actual_streaming",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.failed_chunks])
	finish()
