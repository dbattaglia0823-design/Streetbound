extends SceneTree
## Native, source-map aware driver style and dispatch budget regression.
## Supply an optional actual map archive without switching the active map.
const Style=preload("res://scripts/world/driver_lane_variation.gd")
const Flow=preload("res://scripts/world/traffic_flow.gd")
const TrafficCar=preload("res://scripts/world/traffic_car.gd")
const Police=preload("res://scripts/world/police_pursuit.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const PPM:=20.0
class ActualWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,false,true)
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
func nearest_distance(point:Vector2,path:PackedVector2Array)->float:
	var best:=INF
	for i in range(1,path.size()):
		best=minf(best,point.distance_to(Geometry2D.get_closest_point_to_segment(point,path[i-1],path[i])))
	return best
func run()->void:
	var synthetic:Dictionary={"connector":false,"grade_road":false,"kind":"local","length_px":PPM*200}
	var a:=Style.profile(0);var b:=Style.profile(2)
	check("profile_stable_and_distinct",a==Style.profile(0) and a!=b)
	var left:=Style.offset_px(synthetic,PPM*60,6.5,PPM*1.2,a)
	var right:=Style.offset_px(synthetic,PPM*60,6.5,PPM*1.2,b)
	check("distinct_sides_of_same_lane",left<-.15*PPM and right>.15*PPM and right-left>.6*PPM,[left,right])
	check("wide_body_cannot_leave_lane",absf(Style.offset_px(synthetic,PPM*60,3.0,PPM*1.20,b))<.001)
	check("zero_at_both_junction_mouths",Style.offset_px(synthetic,0,6.5,PPM,a)==0 and Style.offset_px(synthetic,PPM*200,6.5,PPM,b)==0)
	synthetic.connector=true
	check("no_connector_wander",Style.offset_px(synthetic,PPM*60,6.5,PPM,a)==0)
	synthetic.connector=false;synthetic.grade_road=true
	check("no_elevation_wander",Style.offset_px(synthetic,PPM*60,6.5,PPM,b)==0)
	var archive:=str(OS.get_cmdline_user_args()[0]) if not OS.get_cmdline_user_args().is_empty() else "res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"
	var before:=FileAccess.get_sha256("res://worlds/active-world.json")
	var world:=ActualWorld.new()
	world.fixture=JSON.parse_string(FileAccess.get_file_as_string(archive));root.add_child(world)
	var player:VehicleController2D=Vehicle.instantiate();player.surface_provider=world;player.external_input=true;root.add_child(player);world.vehicle=player
	Catalog.select(player,Catalog.find_by_id("acura-integra"));player.set_physics_process(false)
	var flow:=Flow.new();flow.world=world;flow.player=player;flow.enabled=false;root.add_child(flow)
	var lane:=-1
	for edge:Dictionary in flow.network.edges:
		if not bool(edge.connector) and int(edge.road)==0 and int(edge.direction)>0 and float(edge.length_px)>PPM*240.0 and edge.points[0].y/PPM>580 and edge.points[0].y/PPM<586:
			lane=int(edge.id);break
	if lane<0:
		check("real_city_lane_detected",false);quit(1);return
	var displacements:Dictionary={}
	for uid in [0,2]:
		var progress:=PPM*78.0
		var base:Dictionary=flow.network.point_on_edge(lane,progress)
		Grid.teleport(player,Grid.pose(Vector2(base.position)/PPM+Vector2(0,-125),Vector2.RIGHT))
		world.stream_at(base.position)
		var actor:=CharacterBody2D.new();actor.set_script(TrafficCar);actor.position=base.position;actor.rotation=float(base.angle);flow.add_child(actor)
		var agent:Dictionary={"node":actor,"edge":lane,"uid":uid,"progress":progress,"speed":PPM*8.0,"cruise":PPM*9.0,"next":-2,"stop_wait":0.0,"stop_done":false,"driver_style":Style.profile(uid),"style_gain":1.0}
		base=flow._driver_sample(agent,lane,progress)
		actor.position=base.position;actor.rotation=float(base.angle);actor.reset_physics_interpolation()
		flow.agents.append(agent)
		await physics_frame
		var safe:=true;var total:=0.0;var count:=0;var max_step:=0.0;var last:=actor.position
		for frame in 360:
			await physics_frame
			if not flow._tick_agent(0,1.0/120.0):safe=false;break
			var center:Dictionary=flow.network.point_on_edge(lane,float(agent.progress))
			var signed:=Vector2(center.tangent).cross(actor.position-Vector2(center.position))/PPM
			total+=signed;count+=1
			max_step=maxf(max_step,actor.position.distance_to(last)/PPM);last=actor.position
			safe=safe and not actor.recovering and int(agent.edge)==lane and absf(signed)<=Style.MAX_OFFSET_M+.04 and str(world.surface_at(actor.position).name)=="ASPHALT"
		displacements[uid]=total/maxi(count,1)
		check("real_vehicle_safe_smooth_style_%d"%uid,safe and count==360 and float(agent.progress)>progress+PPM*12 and max_step<.4,{"offset_m":displacements[uid],"max_step_m":max_step,"distance_m":(float(agent.progress)-progress)/PPM})
		flow.clear_traffic();await physics_frame;await physics_frame
	check("actual_distinct_traffic_lines",float(displacements[2])-float(displacements[0])>.45,displacements)
	var police:=Police.new();police.world=world;police.player=player;police.traffic=flow;police.shared_session=true;root.add_child(police);police.set_physics_process(false)
	Grid.teleport(player,Grid.pose(Vector2(575,584),Vector2.RIGHT));world.stream_at(player.position);await physics_frame
	var started:=police.start_pursuit(5);var instant:=police.units.size();var max_add:=0
	for frame in 12:
		await process_frame
		var prior:=police.units.size()
		police._dispatch_step();police._dispatch_step()
		max_add=maxi(max_add,police.units.size()-prior)
		if not police._dispatch_pending:break
	check("bounded_responder_dispatch_in_native_world",started and instant<=1 and max_add<=1 and police.units.size()>=2 and police.units.size()<=police.active_limit(),{"initial":instant,"max_per_frame":max_add,"total":police.units.size()})
	police._escape();await physics_frame;await physics_frame
	# Test the police lane shaper on an actual legal city route, independently
	# of pursuit timing or responder randomness.
	Grid.teleport(player,Grid.pose(Vector2(300,584),Vector2.RIGHT));world.stream_at(player.position);await physics_frame
	var route:Dictionary=police.planner.plan(Vector2(300,584),Vector2(640,584),Vector2.RIGHT)
	if route.is_empty():
		check("real_pursuit_route",false);quit(1);return
	var original:=PackedVector2Array()
	for point in route.points_m:original.append(point*PPM)
	for uid in [0,2]:
		var styled:=police._styled_route({"car":player,"driver_style":Style.profile(uid)},route)
		var deviation:=0.0
		for point in styled:deviation=maxf(deviation,nearest_distance(point,original)/PPM)
		check("actual_police_route_preserves_endpoints_and_lane_%d"%uid,styled.size()>=original.size() and styled[0].distance_to(original[0])<.2 and styled[-1].distance_to(original[-1])<.2 and deviation>.15 and deviation<=Style.MAX_OFFSET_M+.12,{"deviation_m":deviation,"samples":styled.size()})
	check("preserve_active_map",before==FileAccess.get_sha256("res://worlds/active-world.json"))
	print("DRIVER STYLE AND DISPATCH: ","PASS" if failures==0 else str(failures)+" failures")
	quit(0 if failures==0 else 1)