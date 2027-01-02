extends SceneTree
const EditSession=preload("res://scripts/dev/native_map_edit_session.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
var failures:Array[String]=[]

class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)

func _initialize()->void:call_deferred("run")
func check(name:String,condition:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if condition else "FAIL",name,detail])
	if not condition:failures.append(name)

func traverse(car:VehicleController2D,world:Node,start_road:int,points:PackedVector2Array,end_road:int)->bool:
	car.global_position=points[0]*20.0
	if not car.reconcile_road_contact(start_road,-6.0):return false
	for destination in points.slice(1):
		var target:=destination*20.0
		while car.global_position.distance_to(target)>.05:
			var step:Vector2=(target-car.global_position).limit_length(10.0)
			var safe:=car._elevation_motion(step)
			if safe.distance_to(step)>.05 or car.move_and_collide(safe)!=null:
				print("Blocked: ",car.global_position/20.0," road=",car.road_contact_id()," desired=",step," allowed=",safe)
				return false
			var contact:Dictionary=world.elevation_at(car.global_position,car.road_contact_id(),car.elevation_m)
			if contact.is_empty():return false
			car._set_elevation_contact(contact)
			if car.road_layer!=-1:return false
	return car.road_contact_id()==end_road

func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:quit(1);return
	var f:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var session:=EditSession.new()
	check("native_editor_loads_same_source_fixture",session.load_source("res://tests/fixtures/tunnel-branch.world.json") and session.doc.roads.size()==6)
	var preview:Array=preload("res://scripts/dev/native_traffic_preview.gd").visual_junctions(f,session.doc.roads,session.doc.roads)
	check("native_editor_preview_has_both_grade_correct_joins",preview.size()==2 and preview.all(func(j:Dictionary)->bool:return int(j.road_layer)==-1),preview.size())
	var auto_source:Array=session.doc.roads.duplicate(true)
	auto_source[0].points=[{"x":80,"y":200},{"x":160,"y":200},{"x":340,"y":200},{"x":420,"y":200}]
	auto_source[0].elevation=Elevation.auto_grade_profile(auto_source[0].points,-1)
	var auto_preview:Array=preload("res://scripts/dev/native_traffic_preview.gd").visual_junctions(f,auto_source,session.doc.roads)
	check("native_editor_preview_also_connects_flat_auto_ramped_tunnel_interior",auto_preview.size()==2 and auto_preview.all(func(j:Dictionary)->bool:return int(j.road_layer)==-1),auto_preview.size())
	var world:=FixtureWorld.new()
	world.fixture=f
	root.add_child(world)
	check("runtime_loads_production_archive",world.initialization_complete and world.has_road_elevation)
	if not world.initialization_complete:quit(1);return
	var car:VehicleController2D=load("res://scenes/vehicle.tscn").instantiate()
	car.position=Vector2(180,200)*20.0;car.external_input=true;car.surface_provider=world
	root.add_child(car);car.set_physics_process(false);world.vehicle=car
	world.stream_at(car.global_position)
	while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
	await physics_frame
	await physics_frame
	check("same_grade_fitted_junctions",world.data.junctions.size()==2 and world.data.junctions.all(func(j:Dictionary)->bool:return int(j.road_layer)==-1))
	var path:=PackedVector2Array([Vector2(170,200),Vector2(200,200),Vector2(200,207),Vector2(250,252),Vector2(300,297),Vector2(310,312),Vector2(380,312)])
	check("actual_car_elevation_motion_and_physical_sweep_into_meet",traverse(car,world,0,path,2))
	path.reverse()
	check("actual_car_elevation_motion_and_physical_sweep_back_to_tunnel",traverse(car,world,2,path,0))
	car.global_position=Vector2(150,200)*20.0
	check("main_tunnel_contact_preserved",car.reconcile_road_contact(0,-6.0))
	check("exterior_wall_stays_physically_closed",car._elevation_motion(Vector2(0,-30)*20.0).length()<8.0*20.0)
	check("surface_deck_does_not_share_underground_collision",car.collision_mask!=Elevation.collision_bits(1,0.0) and car.collision_mask!=Elevation.collision_bits(1,-12.0))
	var graph:=Network.new()
	graph.build(world.data)
	var turns:Dictionary={}
	for edge in graph.edges:
		if not bool(edge.get("connector",false)) or not edge.has("target_lane"):continue
		var target:Dictionary=graph.edges[int(edge.target_lane)]
		if int(edge.road)==int(target.road):continue
		turns[Vector2i(int(edge.road),int(target.road))]=true
	check("traffic_connectors_both_directions_of_each_junction",turns.has(Vector2i(0,1)) and turns.has(Vector2i(1,0)) and turns.has(Vector2i(1,2)) and turns.has(Vector2i(2,1)),turns)
	check("traffic_no_cross_grade_or_parallel_route",turns.keys().all(func(p:Vector2i)->bool:return p.x<3 and p.y<3))
	for j in world.data.junctions:
		check("junction_coping_has_open_approaches",not j.curbs.is_empty() and j.approaches.size()==3)
	car.queue_free();world.queue_free()
	await process_frame
	print("TUNNEL BRANCH: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
