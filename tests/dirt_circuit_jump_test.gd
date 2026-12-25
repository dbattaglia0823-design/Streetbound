extends SceneTree
## Run in an isolated profile on the exact published Testing Map. The stock
## authored rival starts from the real grid and advances actual checkpoints.
## Optional -- alfa-romeo-giulia full drives every ordered gate of one lap.
const Race=preload("res://scripts/network/online_friend_race.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const RoadJump=preload("res://scripts/world/road_jump.gd")
var failures:Array[String]=[]
var landed:Array[bool]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("DIRT CIRCUIT JUMP: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
func run()->void:
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var race:Node
	for r in main.extra_races:
		r.set_physics_process(false)
		if r.definition.id=="race-2":race=r
	if not check("actual_testing_dirt_circuit",is_instance_valid(race) and race.definition.name=="Dirt Circuit"):finish();return
	main.ground.get_node("AmbientTraffic").enabled=false
	main.vehicle_ownership.persist_enabled=false
	main.vehicle_damage_service.persist_enabled=false
	main.vehicle_ownership.player_xp=10000000
	main.vehicle_ownership.car_xp[main.vehicle_ownership.active_id]=10000000
	Grid.teleport(main.vehicle,Grid.player_slot(race.definition))
	main.vehicle.reconcile_road_contact(-1,0.0)
	main.vehicle.external_input=true
	main.vehicle.command=Vector4(0,1,0,1)
	main.ground.stream_at(main.vehicle.global_position)
	race.definition=race.definition.duplicate(true)
	race.definition.enemy_starts=[race.definition.enemy_starts[0]]
	var args:=OS.get_cmdline_user_args()
	var model:=args[0] if args.size()>0 else "acura-tlx"
	if not check("original_authored_opponent_model",model in race.definition.opponent_pool):finish();return
	race.definition.opponent_pool=[model]
	race.definition.laps=1
	var preview:=Navigation.new()
	preview.setup(race.preview_course(),true)
	var mp:=Race.authored_event_spec(race.definition,preview,main.ground,race.network)
	check("host_authored_human_circuit_uses_same_shortened_route",not mp.is_empty() and absf(float(mp.get("length",0))-2868.0)<5.0,preview.length_m)
	check("no_arbitrary_offroad_or_crosswise_ramp_shortcut",not RoadJump.race_jump_bridge(main.ground,Vector2(450,580),Vector2(500,581)) and not RoadJump.race_jump_bridge(main.ground,Vector2(536,930),Vector2(536,978)))
	if not check("actual_authored_jump_route_prepared",race._prepare_guidance() and race._course_has_jump_bridge and absf(race.navigation.length_m-2868.0)<5.0,race.navigation.length_m):finish();return
	# Only the real countdown may release a staged racer.
	if not check("stock_rival_spawns_from_real_grid",race.start_race() and race.rivals.size()==1,race._lock_reason()):finish();return
	var car:VehicleController2D=race.rivals[0]
	var driver:Node=race.rival_drivers[0]
	# World collision streaming follows the actual physical rival for this
	# isolated test. No car transforms, velocity, progress or power are
	# assigned after the normal authored grid setup.
	main.ground.vehicle=car
	main.ground.stream_at(car.global_position)
	car.jump_finished.connect(func(success:bool):landed.append(success))
	var grid_position:=car.global_position
	race.set_physics_process(true)
	var held:=true
	var countdown_frames:=0
	for frame in 800:
		if race.state!="countdown":break
		held=held and car.race_grid_owned_by(race) and car.global_position.distance_to(grid_position)<.01
		countdown_frames+=1
		await physics_frame
	if not check("real_countdown_holds_and_releases_grid",held and countdown_frames>=350 and race.state=="running" and not car.race_grid_locked(),[countdown_frames,race.state]):finish();return
	var high:=0.0
	var airborne_frames:=0
	var next:=1
	var finished:=false
	var reversed:=0
	var contacts:=0
	var gates:Array[int]=[]
	for frame in (28000 if "full" in args else 5000):
		await physics_frame
		var progress:Dictionary=race.rival_progress[0]
		if car.is_airborne():airborne_frames+=1;high=maxf(high,car.jump_height_m)
		if car.reversing:reversed+=1
		contacts+=car.get_slide_collision_count()
		if int(progress.next)!=next:
			next=int(progress.next);gates.append(next)
			print("ACTUAL GATE ",next," at ",car.global_position/20.0," t ",race.elapsed)
		if float(progress.finished)>=0:finished=true;break
		if next>=3 and not "full" in args:finished=true;break
	var expected:Array[int]=[]
	if "full" in args:
		for i in range(2,race.checkpoints.size()):expected.append(i)
		expected.append(0)
	else:expected=[2,3]
	check("actual_ordered_gates_completed",finished and gates==expected,{"gates":gates,"seconds":race.elapsed})
	check("actual_physical_ramp_launch_and_clean_landing",airborne_frames>20 and high>1.0 and landed==[true],{"airborne_frames":airborne_frames,"height_m":high,"landed":landed})
	check("no_reversing_or_collision_on_course",reversed==0 and contacts==0,{"reverse_frames":reversed,"contacts":contacts,"position":car.global_position/20.0})
	driver.stop()
	finish()
