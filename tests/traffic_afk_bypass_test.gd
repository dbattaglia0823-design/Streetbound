extends SceneTree
## Production baked surface, actual CharacterBody collision sweeps, player
## body, directed lanes and real TrafficFlow physics. No position writes after
## placement; full maneuvers are physically executed at normal 60Hz steps.
const Flow=preload("res://scripts/world/traffic_flow.gd")
const Car=preload("res://scripts/world/traffic_car.gd")
const Bypass=preload("res://scripts/world/traffic_afk_bypass.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const PPM:=20.0
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)
var world:Node2D
var flow:Node
var player:VehicleController2D
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail]);if not ok:failures.append(label)
func edge_for(road:int,direction:int,lane:int,ordinal:=0)->int:
	for edge in flow.network.edges:
		if not bool(edge.connector) and int(edge.road)==road and int(edge.direction)==direction and int(edge.lane)==lane:
			if ordinal==0:return int(edge.id)
			ordinal-=1
	return -1
func spawn(edge_id:int,station:float,id:int,speed:=10.0)->Dictionary:
	var row:Dictionary=flow.network.point_on_edge(edge_id,station*PPM)
	var actor:=CharacterBody2D.new();actor.set_script(Car);actor.position=row.position;actor.rotation=float(row.angle);flow.add_child(actor)
	actor.set_lane_grade(world,int(flow.network.edges[edge_id].road),float(row.height_m),bool(flow.network.edges[edge_id].grade_road))
	var agent:Dictionary={"node":actor,"edge":edge_id,"uid":id,"progress":station*PPM,"speed":speed*PPM,"cruise":speed*PPM,"next":-2,"stop_wait":0.0,"stop_done":false}
	flow.agents.append(agent)
	return agent
func place_player(edge_id:int,station:float)->void:
	var sample:Dictionary=flow.network.point_on_edge(edge_id,station*PPM)
	Grid.teleport(player,Grid.pose(Vector2(sample.position)/PPM,Vector2(sample.tangent)))
	var height:=float(sample.height_m)
	player.reconcile_road_contact(int(flow.network.edges[edge_id].road) if absf(height)>.05 else -1,height)
	player.linear_velocity=Vector2.ZERO;world.stream_at(player.position)
func clear()->void:
	flow.clear_traffic();await physics_frame;await physics_frame
func scenario(label:String,road:int,lane:int,expects_pass:bool,with_blocker:=false,release:=false,near_end:=false)->void:
	var edge:=edge_for(road,1,lane)
	if edge<0:check(label+"_edge",false);return
	var station:=70.0 if not near_end else float(flow.network.edges[edge].length_px)/PPM-70.0
	var actor:=spawn(edge,station,1,10.0)
	var blocker_station:=station+42.0
	place_player(edge,blocker_station)
	var obstacle:StaticBody2D=null
	if with_blocker:
		# Physical barrier in the tempting adjacent or opposing lane.
		var neighbor:=edge_for(road,1,lane-1) if lane>0 else edge_for(road,-1,0)
		var other_station:=station+32.0 if lane>0 else float(flow.network.edges[neighbor].length_px)/PPM-station-32.0
		var row:Dictionary=flow.network.point_on_edge(neighbor,other_station*PPM)
		obstacle=StaticBody2D.new();obstacle.position=row.position;var shape:=CollisionShape2D.new();var rect:=RectangleShape2D.new();rect.size=Vector2(PPM*1.5,PPM*9.0);shape.shape=rect;shape.rotation=float(row.angle);obstacle.add_child(shape);world.add_child(obstacle)
	await physics_frame
	var max_offset:=0.0;var started:=false;var impact_free:=true;var max_height_error:=0.0;var paved:=true;var passed:=false;var resumed:=false;var first_end:=0.0
	for tick in 1200:
		await physics_frame
		if release and tick==420 and is_instance_valid(obstacle):
			first_end=float(actor.progress)/PPM;obstacle.queue_free();obstacle=null
		var node:Node2D=actor.node
		if not flow._tick_agent(0,1.0/60.0):break
		var sample:Dictionary=flow.network.point_on_edge(int(actor.edge),float(actor.progress))
		var offset:=node.position.distance_to(Vector2(sample.position))/PPM
		max_offset=maxf(max_offset,offset)
		started=started or not actor.get("bypass",{}).is_empty()
		impact_free=impact_free and not node.recovering and player.linear_velocity.length()<.01
		max_height_error=maxf(max_height_error,absf(float(node.elevation_m)-float(sample.height_m)))
		if absf(float(node.elevation_m))<.1:paved=paved and str(world.surface_at(node.position).name)=="ASPHALT"
		passed=float(actor.progress)/PPM>blocker_station+8.0
		resumed=passed and actor.get("bypass",{}).is_empty() and offset<.12
		if resumed:break
	var details={"progress_m":float(actor.progress)/PPM,"blocker_m":blocker_station,"side_offset_m":max_offset,"queue_before_release_m":first_end,"started":started,"returned":resumed,"collision_free":impact_free,"grade_error_m":max_height_error}
	check(label,impact_free and paved and max_height_error<.1 and (started and resumed and max_offset>2.5 if expects_pass else not passed and not started and max_offset<.12) and (not release or first_end<blocker_station-5.0),details)
	if is_instance_valid(obstacle):obstacle.queue_free()
	await clear()
func encounter(new_after_start:bool)->void:
	var edge:=edge_for(1,1,0);var reverse:=edge_for(1,-1,0)
	var actor:=spawn(edge,70.0,1,10.0);place_player(edge,112.0)
	var oncoming:Dictionary={}
	if not new_after_start:oncoming=spawn(reverse,float(flow.network.edges[reverse].length_px)/PPM-150.0,2,10.0)
	await physics_frame
	var started:=false;var aborted:=false;var passed:=false;var collision_free:=true;var before_oncoming:=true;var started_during_occupied:=false
	for tick in 1800:
		await physics_frame
		if not oncoming.is_empty():
			if not flow._tick_agent(1,1.0/60.0):break
			before_oncoming=oncoming.node.position.x>actor.node.position.x-PPM*18.0
		if not flow._tick_agent(0,1.0/60.0):break
		var plan:Dictionary=actor.get("bypass",{})
		if not plan.is_empty():
			started=true;aborted=aborted or bool(plan.get("aborting",false))
			if before_oncoming and not new_after_start:started_during_occupied=true
			if new_after_start and oncoming.is_empty():
				# A car joins from the opposite end after the pass begins;
				# then both travel using only the real directed physics flow.
				var current:=float(actor.progress)/PPM
				oncoming=spawn(reverse,float(flow.network.edges[reverse].length_px)/PPM-current-55.0,2,12.0)
		collision_free=collision_free and not actor.node.recovering and (oncoming.is_empty() or not oncoming.node.recovering) and player.linear_velocity.length()<.01
		passed=float(actor.progress)/PPM>120.0 and actor.get("bypass",{}).is_empty()
		if passed:break
	check("oncoming_appears_mid_pass_safe_return_then_retry" if new_after_start else "moving_oncoming_gap_queues_then_passes",collision_free and started and passed and (aborted if new_after_start else not started_during_occupied),{"aborted":aborted,"started_before_clear":started_during_occupied,"passed":passed,"progress":float(actor.progress)/PPM,"collision_free":collision_free})
	await clear()

func moving_player()->void:
	var edge:=edge_for(0,1,1);var actor:=spawn(edge,70.0,1,10.0);place_player(edge,112.0)
	await physics_frame
	var moved:=false;var returned:=false;var safe:=true
	for tick in 1000:
		await physics_frame
		if not flow._tick_agent(0,1.0/60.0):break
		var plan:Dictionary=actor.get("bypass",{})
		if not plan.is_empty():moved=true
		if moved:player.step_vehicle(1.0/60.0,Vector4(.35,0,0,0))
		safe=safe and not actor.node.recovering
		if moved and plan.is_empty() and float(actor.progress)/PPM>120.0:
			returned=true;break
	check("AFK_player_resumes_motion_mid_pass",moved and returned and safe and player.linear_velocity.length()>1.0,{"returned":returned,"player_mps":player.linear_velocity.length(),"actor_m":float(actor.progress)/PPM})
	await clear()

func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:quit(1);return
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(str(args[0])))
	world=FixtureWorld.new();world.fixture=data;root.add_child(world)
	check("production_baked_world",world.initialization_complete)
	player=Vehicle.instantiate();player.surface_provider=world;player.external_input=true;root.add_child(player);player.set_physics_process(false);world.vehicle=player
	flow=Node2D.new();flow.set_script(Flow);flow.world=world;flow.player=player;flow.enabled=false;flow.maximum_vehicles=0;world.add_child(flow)
	await scenario("same_direction_multilane_bypass",0,1,true)
	await scenario("clear_dashed_opposing_bypass",1,0,true)
	await scenario("occupied_opposing_lane_queue_then_retry",1,0,true,true,true)
	await scenario("physical_adjacent_obstacle_queues",0,1,false,true)
	await scenario("solid_centerline_queue_no_overtake",2,0,false)
	await scenario("narrow_unmarked_queue",3,0,false)
	await scenario("raised_deck_queue_no_overtake",4,1,false)
	await scenario("junction_approach_queue_no_crossing",5,0,false,false,false,true)
	await encounter(false)
	await encounter(true)
	await moving_player()
	print("AMBIENT AFK RUNTIME: ","PASS" if failures.is_empty() else str(failures));quit(0 if failures.is_empty() else 1)
