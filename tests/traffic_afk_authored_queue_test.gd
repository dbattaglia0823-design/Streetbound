extends SceneTree
## Actual immutable authored map, real directed local lane and physically queued
## traffic. Optional archive path is useful for an isolated user-map repro.
const Flow=preload("res://scripts/world/traffic_flow.gd")
const Car=preload("res://scripts/world/traffic_car.gd")
const Style=preload("res://scripts/world/driver_lane_variation.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const PPM:=20.0
const DEFAULT_ARCHIVE:="res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,false,true)
var world:Node2D
var flow:Node
var player:VehicleController2D
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)

func spawn(edge_id:int,station:float,id:int,speed:=0.0)->Dictionary:
	var row:Dictionary=flow.network.point_on_edge(edge_id,station*PPM)
	var actor:=CharacterBody2D.new()
	actor.set_script(Car);actor.position=row.position;actor.rotation=float(row.angle)
	flow.add_child(actor)
	actor.set_lane_grade(world,int(flow.network.edges[edge_id].road),float(row.height_m),bool(flow.network.edges[edge_id].grade_road))
	var agent:Dictionary={"node":actor,"edge":edge_id,"uid":id,"progress":station*PPM,"speed":speed*PPM,"cruise":10.0*PPM,"next":-2,"stop_wait":0.0,"stop_done":false}
	# Start the actor with the same stable profile as ordinary spawned
	# traffic. The approach should still clear AFK players safely.
	agent.driver_style=Style.profile(id)
	agent.style_gain=1.0
	var styled:Dictionary=flow._driver_sample(agent,edge_id,station*PPM)
	actor.position=styled.position;actor.rotation=float(styled.angle)
	actor.reset_physics_interpolation()
	flow.agents.append(agent)
	return agent

func scenario(label:String,edge:int,event_distance:float,expects_pass:bool,front_gap:float,queue_count:int,with_oncoming:=false)->void:
	var station:=48.5
	var base:Dictionary=flow.network.point_on_edge(edge,station*PPM)
	var tangent:Vector2=base.tangent
	var side:=Vector2(-tangent.y,tangent.x)
	Grid.teleport(player,Grid.pose((Vector2(base.position)-side*PPM*1.5)/PPM,tangent))
	player.reconcile_road_contact(-1,0.0);player.linear_velocity=Vector2.ZERO
	world.stream_at(player.position)
	flow.event_closed_road=0 if event_distance>=0.0 or event_distance==-2.0 else -1
	if flow.has_method("set_road_event"):
		flow.set_road_event(flow.event_closed_road,Vector2.INF if event_distance==-2.0 else Vector2(flow.network.point_on_edge(edge,(station+maxf(0.0,event_distance))*PPM).position))
	var queue:Array[Dictionary]=[]
	for i in queue_count:queue.append(spawn(edge,station-front_gap-i*8.0,i+1,0.0 if front_gap<15 else 6.0))
	var opposing:Dictionary={}
	if with_oncoming:
		for e in flow.network.edges:
			if e.connector or int(e.road)!=0 or int(e.direction)==int(flow.network.edges[edge].direction):continue
			if int(e.start_j)==int(flow.network.edges[edge].end_j) and int(e.end_j)==int(flow.network.edges[edge].start_j):
				opposing=spawn(int(e.id),float(e.length_px)/PPM-station-65.0,99,8.0)
				break
		if opposing.is_empty():check(label+"_opposite_lane",false);return
	await physics_frame
	var safe:=true
	var entered_occupied:=false
	var started:=false
	var completed:=0
	var cleared:Dictionary={}
	var maximum:=0.0
	var first_gap:=0.0
	var elapsed_seconds:=0.0
	for tick in 3600:
		await physics_frame
		elapsed_seconds=float(tick+1)/60.0
		if not opposing.is_empty():
			if not flow._tick_agent(queue.size(),1.0/60.0):
				# Opposing car has left the real local span, safely beyond the
				# maneuver. Remove only the deliberately injected test actor.
				opposing.node.queue_free();flow.agents.remove_at(queue.size());opposing={}
			else:safe=safe and not opposing.node.recovering
		for i in range(queue.size()):
			var agent:Dictionary=queue[i]
			if not flow._tick_agent(i,1.0/60.0):
				safe=false
				break
			var actor:Node2D=agent.node
			safe=safe and not actor.recovering and player.linear_velocity.length()<.01 and str(world.surface_at(actor.position).name)=="ASPHALT"
			var sample:Dictionary=flow.network.point_on_edge(int(agent.edge),float(agent.progress))
			maximum=maxf(maximum,actor.position.distance_to(Vector2(sample.position))/PPM)
			started=started or not agent.get("bypass",{}).is_empty()
			if not opposing.is_empty() and not agent.get("bypass",{}).is_empty():
				var relative:=Vector2(opposing.node.position)-Vector2(actor.position)
				entered_occupied=entered_occupied or relative.dot(tangent)>-PPM*18.0
			if int(agent.edge)==edge and float(agent.progress)/PPM>station+8.0 and agent.get("bypass",{}).is_empty() and actor.position.distance_to(Vector2(sample.position))<PPM*.12:
				cleared[int(agent.uid)]=true
		completed=cleared.size()
		if tick==600:first_gap=station-float(queue[0].progress)/PPM
		if not safe or (expects_pass and completed==queue_count):break
		if not expects_pass and tick>=900:break
	check(label,safe and not entered_occupied and (started and completed==queue_count if expects_pass else not started and completed==0),
		{"started":started,"completed":completed,"expected":queue_count,"safe":safe,"entered_occupied":entered_occupied,"max_offset":maximum,"front_gap_10s":first_gap,"elapsed_seconds":elapsed_seconds,"stations":queue.map(func(a):return float(a.progress)/PPM)})
	flow.clear_traffic();await physics_frame;await physics_frame

func run()->void:
	var args:=OS.get_cmdline_user_args()
	var archive:=str(args[0]) if not args.is_empty() else DEFAULT_ARCHIVE
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(archive))
	world=FixtureWorld.new();world.fixture=data;root.add_child(world)
	if not world.initialization_complete:check("actual_archive_ready",false);quit(1);return
	player=Vehicle.instantiate();player.surface_provider=world;player.external_input=true;root.add_child(player)
	if not Catalog.select(player,Catalog.find_by_id("audi-rs3")):check("real_player_catalog_car",false);quit(1);return
	player.set_physics_process(false);world.vehicle=player
	flow=Node2D.new();flow.set_script(Flow);flow.world=world;flow.player=player;flow.enabled=false;flow.maximum_vehicles=0;world.add_child(flow)
	var lane:=-1
	for e in flow.network.edges:
		if e.connector or int(e.road)!=0:continue
		var points:PackedVector2Array=e.points
		# Both the bundled snapshot and the edited first-playable map retain
		# this long city corridor; their exact mouth stations differ.
		if points[0].x/PPM>190 and points[0].x/PPM<300 and points[-1].x/PPM>550 and points[0].y/PPM>580 and points[0].y/PPM<586 and float(e.length_px)>PPM*240.0:lane=int(e.id);break
	if lane<0:check("actual_eastbound_lane",false);quit(1);return
	check("actual_eastbound_lane",true,lane)
	await scenario("ordinary_approach_to_AFk",lane,-1,true,32.0,1)
	await scenario("already_queued_off_center_AFk",lane,-1,true,8.5,5)
	await scenario("distant_same_road_event_queue_clears",lane,180.0,true,8.5,5)
	await scenario("tight_queue_waits_for_moving_oncoming",lane,-1,true,8.5,1,true)
	await scenario("nearby_road_event_no_opposing_pass",lane,12.0,false,8.5,1)
	await scenario("unknown_legacy_event_still_blocks",lane,-2.0,false,8.5,1)
	print("AUTHORED AFK QUEUE: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
