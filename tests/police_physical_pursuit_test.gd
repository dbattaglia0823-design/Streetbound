extends SceneTree
## Actual native NPC physics using the immutable Crown map and regular vehicle,
## traffic network, police dispatch and pursuit driver. No active-play writes.
const Pub=preload("res://scripts/world/world_publication.gd")
const Traffic=preload("res://scripts/world/traffic_flow.gd")
const Police=preload("res://scripts/world/police_pursuit.gd")
const Tactics=preload("res://scripts/world/police_tactics.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
var failures:=0
class ActualWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:
		_initialize_archive(fixture,false,true)
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await physics_frame
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var prior:=FileAccess.get_sha256(Pub.MANIFEST)
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json"))
	var candidate:=Pub.resolve_manifest(descriptor)
	var world:=ActualWorld.new()
	world.fixture=JSON.parse_string(FileAccess.get_file_as_string(candidate.archive));root.add_child(world)
	if not check("actual_published_world_initializes",world.initialization_complete):quit(1);return
	var car:VehicleController2D=Vehicle.instantiate()
	car.external_input=true;car.surface_provider=world
	root.add_child(car);world.vehicle=car
	Catalog.select(car,Catalog.find_by_id("acura-integra"));car.external_input=true
	var traffic:=Traffic.new();traffic.world=world;traffic.player=car;traffic.enabled=false
	root.add_child(traffic)
	var police:=Police.new();police.world=world;police.player=car;police.traffic=traffic;police.shared_session=true;root.add_child(police)
	var pd:=Driver.new();root.add_child(pd);pd.cruise_speed_mps=7.0
	var tiers:Array=[1,3,4,5,2]
	var args:=OS.get_cmdline_user_args()
	if "--escape" in args:tiers=[]
	elif not args.is_empty():tiers=[int(args[0])]
	var start:=Vector2(49.8,1500)
	var heading:=Vector2.UP
	var route:=PackedVector2Array([start*20.0,(start+heading*1000.0)*20.0])
	for tier in tiers:
		police._escape();await frames(2)
		car.spawn_transform=Transform2D(Vector2.UP.angle_to(heading),start*20.0)
		car.reset_vehicle();car.external_input=true
		world.stream_at(car.global_position);await frames(60)
		pd.stop();pd.setup(car,route);pd.cruise_speed_mps=7.0;pd.launch()
		await frames(120)
		var origin:=car.global_position/20.0
		var options: Array=police._spawn_candidates()
		police.last_seen_position_m=origin;police.last_seen_heading=heading
		var initial_block_options: Array=police._roadblock_candidates()
		print("SPAWN CANDIDATES tier=",tier," player=",origin," surface=",world.surface_at(car.global_position)," count=",options.size()," preblock=",initial_block_options.size())
		if not check("normal_dispatch",police.start_pursuit(tier),tier):continue
		var units_peak:=police.units.size()
		var roles:Dictionary={};var max_speed:=0.0;var blocker_speed:=0.0;var active_block_ticks:=0;var attempts:=0;var target_prev:=Vector2.INF;var best_block_distance:=INF;var max_moved:=0.0;var prior_positions:Dictionary={}
		var chasing:=0;var observed:=0;var block_occupancy:=0;var ground_samples:=0;var jumps:=0;var max_blockers:=0;var stale:=0;var early_medium:=false
		for tick in 4200:
			await physics_frame
			if police.wanted_level==0:break
			if police.phase=="chase":chasing+=1
			if police.lost_sight_clock<=0.0:observed+=1
			units_peak=maxi(units_peak,police.units.size())
			if police.roadblock_position_m.is_finite() and police.roadblock_position_m!=target_prev:
				attempts+=1;target_prev=police.roadblock_position_m
				if tier==3 and police.confirmed_block_sight_seconds<Tactics.MEDIUM_BLOCK_SIGHT_SECONDS:early_medium=true
				for entry in police.units:
					if bool(entry.get("blocking",false)):stale+=1
			var blockers_now:=0
			for entry in police.units:
				var officer:VehicleController2D=entry.car
				if not is_instance_valid(officer):continue
				var serial:int=entry.serial
				var position:=officer.global_position/20.0
				if not prior_positions.has(serial):
					prior_positions[serial]=position
				else:
					if Vector2(prior_positions[serial]).distance_to(position)>2.0:jumps+=1
					prior_positions[serial]=position
				var role:String=entry.role
				roles[role]=true
				max_speed=maxf(max_speed,officer.linear_velocity.length())
				ground_samples+=1 if absf(officer.elevation_m)<.1 else 0
				if role=="roadblock":
					blockers_now+=1
					blocker_speed=maxf(blocker_speed,officer.linear_velocity.length())
					if police.roadblock_position_m.is_finite():
						active_block_ticks+=1
						best_block_distance=minf(best_block_distance,position.distance_to(police.roadblock_position_m))
					if bool(entry.blocking):
						block_occupancy+=1
						if officer.road_layer!=0 or absf(officer.elevation_m)>.1:stale+=1
			max_blockers=maxi(max_blockers,blockers_now)
		print("PHYSICAL PURSUIT ",JSON.stringify({"heat":tier,"player_m":car.global_position/20.0,"distance":origin.distance_to(car.global_position/20.0),"units_peak":units_peak,"roles":roles.keys(),"peak_mps":max_speed,"blocker_mps":blocker_speed,"block_attempts":attempts,"block_ticks":active_block_ticks,"best_block_m":best_block_distance if is_finite(best_block_distance) else -1,"blocking_ticks":block_occupancy,"chase_ticks":chasing,"observed_ticks":observed,"ground_samples":ground_samples,"discontinuities":jumps,"state":police.phase,"max_blockers":max_blockers,"stale_occupancy":stale,"early_medium":early_medium}))
		check("real_response_and_no_teleports",units_peak>0 and units_peak<=int(Tactics.profile(tier).units) and max_speed>5 and max_speed<=float(Tactics.profile(tier).cruise_mps)+.5 and jumps==0,tier)
		check("single_blocker_no_stale_or_early_medium",max_blockers<=1 and stale==0 and not early_medium,tier)
		check("tiered_actual_block_occupancy",max_blockers==0 and attempts==0 if tier<3 else attempts>0 and max_blockers==1 and block_occupancy>0,tier)
		# Confirm a real previous blocking assignment can safely release immediately
		# without changing any vehicle pose or requesting a new spawn.
		var poses:Dictionary={};var prior_count:=police.units.size()
		for entry in police.units:poses[entry.serial]=entry.car.global_position
		police._clear_blocking_target()
		check("assignment_clear_keeps_real_actors_and_releases_brake",police.units.size()==prior_count and police.units.all(func(entry:Dictionary):return not bool(entry.get("blocking",false)) and entry.car.global_position==poses[entry.serial]),tier)
		pd.stop()
	# Only cleanup after the controlled samples, never counted as an escape.
	if args.is_empty() or "--escape" in args:
		police._escape();await frames(2)
		car.spawn_transform=Transform2D(Vector2.UP.angle_to(heading),start*20.0)
		car.reset_vehicle();car.external_input=true
		world.stream_at(car.global_position);await frames(60)
		pd.setup(car,PackedVector2Array([start*20.0,(start+heading*1280.0)*20.0]));pd.cruise_speed_mps=7.0;pd.launch();await frames(120)
		var outcomes:Dictionary={"clean":0,"bust":0}
		police.clean_escape.connect(func(heat:int):outcomes.clean=heat)
		police.busted.connect(func(_reason:String):outcomes.bust+=1)
		var escape_from:=car.global_position/20.0
		check("escape_starts_actual_response",police.start_pursuit(1) and not police.units.is_empty(),police.units.size())
		pd.cruise_speed_mps=30.0
		var escape_peak:=0.0;var had_search:=false
		for tick in 6000:
			await physics_frame
			escape_peak=maxf(escape_peak,car.linear_velocity.length())
			had_search=had_search or police.phase=="search"
			if police.wanted_level==0:break
		check("actual_clean_escape_without_reset",outcomes.clean==1 and outcomes.bust==0 and police.wanted_level==0 and had_search and escape_from.distance_to(car.global_position/20.0)>250.0,[outcomes,escape_peak,escape_from.distance_to(car.global_position/20.0),police.phase])
		pd.stop()
	check("publication_invariant",prior==FileAccess.get_sha256(Pub.MANIFEST))
	print("POLICE PHYSICAL PROBE: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
