extends SceneTree
## Directed shortest-distance tests without loading the multi-gigabyte game world.
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
var failures: Array[String]=[]

class FakeNetwork:
	extends RefCounted
	var edges: Array[Dictionary]=[]

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool,detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)

func add_edge(graph: FakeNetwork, road: int, line: Array[Vector2], following: Array[int]=[]) -> int:
	var path:=PackedVector2Array()
	var stations:=PackedFloat64Array([0.0])
	for point in line:
		var pixel:=point*20.0
		if not path.is_empty():stations.append(stations[-1]+path[-1].distance_to(pixel))
		path.append(pixel)
	var id:=graph.edges.size()
	graph.edges.append({"id":id,"road":road,"connector":false,"points":path,
		"stations":stations,"length_px":stations[-1],"next":following.duplicate()})
	return id

func make_planner(graph: FakeNetwork,road_names: Array[String]) -> Variant:
	var roads: Array=[]
	for title in road_names:roads.append({"name":title})
	var planner:=Planner.new()
	planner.setup(graph,{"roads":roads})
	return planner

func valid_chain(graph: FakeNetwork,result: Dictionary) -> bool:
	if result.is_empty():return false
	var chosen: Array=result.edges
	for i in range(1,chosen.size()):
		if not (graph.edges[int(chosen[i-1])].next as Array).has(int(chosen[i])):
			return false
	return true

## The original exhaustive path remains the oracle: same exact projection,
## no cached bounds, independent copy of every edge. No timing thresholds.
func _bounds_oracle(graph:RefCounted,archive:Dictionary)->RefCounted:
	var exact:=FakeNetwork.new()
	for source in graph.edges:
		var e:Dictionary=source.duplicate(true)
		e.erase("route_bounds_min");e.erase("route_bounds_max")
		exact.edges.append(e)
	var oracle:=Planner.new();oracle.setup(exact,archive)
	return oracle


func _bounds_edge(graph:RefCounted,road:int,line:Array[Vector2],connector:=false,start_h:=0.0,end_h:=0.0)->int:
	var points:=PackedVector2Array()
	for point in line:points.append(point*20.0)
	return graph._add_edge({"points":points,"road":road,"connector":connector,"speed_px":200.0,"start_height_m":start_h,"end_height_m":end_h})


func _test_route_bounds()->void:
	var graph:=Network.new()
	_bounds_edge(graph,0,[Vector2(0,0),Vector2(20,0)])
	_bounds_edge(graph,0,[Vector2(20,0),Vector2(30,0)],true)
	_bounds_edge(graph,1,[Vector2(30,0),Vector2(100,0)])
	_bounds_edge(graph,2,[Vector2(500,250),Vector2(25,5),Vector2(1000,250)])
	_bounds_edge(graph,3,[Vector2(2000,0),Vector2(2050,0)])
	_bounds_edge(graph,4,[Vector2(5,0),Vector2(65,0)],false,0.0,6.0)
	_bounds_edge(graph,5,[Vector2(5,0),Vector2(65,0)],false,0.0,-6.0)
	_bounds_edge(graph,6,[Vector2(-1000,-1000),Vector2(-1000,-500)])
	graph.edges[0].next=[1];graph.edges[1].next=[2]
	var archive:Dictionary={"roads":[{"name":"A"},{"name":"B"},{"name":"Long Curve"},{"name":"Distant Named"},{"name":"Up"},{"name":"Down"},{"name":"Negative"}]}
	var fast:=Planner.new();fast.setup(graph,archive)
	var oracle:=_bounds_oracle(graph,archive)
	var all_match:=true
	var comparisons:=0
	var probes:Array[Vector2]=[Vector2(10,250),Vector2(10,249.999),Vector2(10,250.001),Vector2(25,5),Vector2(25,4.999),Vector2(25,5.001),Vector2(25,-5),Vector2(25,0),Vector2(0,-250),Vector2(-250,0),Vector2(65,0),Vector2(35,0),Vector2(-1000,-750),Vector2(999,999)]
	for at in probes:
		for heading in [Vector2.ZERO,Vector2.RIGHT,Vector2.LEFT]:
			for road in ["","A","B","Long Curve","Distant Named","Up","Down","Negative"]:
				for layer in [-1,0,1]:
					for include in [false,true]:
						var expected:Array=oracle._candidates(at*20.0,heading,road,layer,include)
						var actual:Array=fast._candidates(at*20.0,heading,road,layer,include)
						comparisons+=1
						all_match=all_match and actual==expected
	var rng:=RandomNumberGenerator.new();rng.seed=34932
	for i in 1000:
		var at:=Vector2(rng.randf_range(-1700,2400),rng.randf_range(-1400,500))*20.0
		var heading:=Vector2.from_angle(rng.randf_range(-PI,PI))
		var layer:=rng.randi_range(-1,1)
		var expected:Array=oracle._candidates(at,heading,"",layer,bool(i%2))
		var actual:Array=fast._candidates(at,heading,"",layer,bool(i%2))
		all_match=all_match and actual==expected
		comparisons+=1
	check("cached_route_bounds_match_exhaustive_candidates_on_all_grades",all_match,comparisons)
	check("route_bounds_include_interior_curve_vertices",graph.edges[3].route_bounds_min==Vector2(500,100) and graph.edges[3].route_bounds_max==Vector2(20000,5000))
	check("named_route_access_retains_unlimited_distance",fast._candidates(Vector2.ZERO,Vector2.RIGHT,"Distant Named",0,false).size()==1)
	check("connector_access_includes_exact_five_metre_boundary",fast._candidates(Vector2(25,5)*20.0,Vector2.RIGHT,"A",0,true).any(func(c:Dictionary)->bool:return int(c.edge)==1))
	check("connector_access_rejects_beyond_five_metres",not fast._candidates(Vector2(25,5.01)*20.0,Vector2.RIGHT,"A",0,true).any(func(c:Dictionary)->bool:return int(c.edge)==1))
	var expected_path:Dictionary=oracle.plan_waypoint(Vector2(5,0),Vector2(95,0),Vector2.RIGHT,0,0,0,1)
	var actual_path:Dictionary=fast.plan_waypoint(Vector2(5,0),Vector2(95,0),Vector2.RIGHT,0,0,0,1)
	check("route_bounds_preserve_full_directed_waypoint_result",not expected_path.is_empty() and actual_path==expected_path)
	# Keep the same graph and planner objects across replacement edge sets,
	# even a same-count rebuild must not retain earlier access bounds.
	graph.edges.clear()
	_bounds_edge(graph,0,[Vector2(600,100),Vector2(620,100)])
	var exact:=_bounds_oracle(graph,archive)
	var first:Array=fast._candidates(Vector2(610,100)*20.0,Vector2.RIGHT,"",0,true)
	graph.edges.clear()
	_bounds_edge(graph,0,[Vector2(-600,-100),Vector2(-620,-100)])
	exact=_bounds_oracle(graph,archive)
	var current:Array=fast._candidates(Vector2(-610,-100)*20.0,Vector2.LEFT,"",0,true)
	check("route_bounds_follow_rebuilt_graph_not_previous_edges",first.size()==1 and current.size()==1 and current==exact._candidates(Vector2(-610,-100)*20.0,Vector2.LEFT,"",0,true) and fast._candidates(Vector2(610,100)*20.0,Vector2.RIGHT,"",0,true).is_empty())


func _run() -> void:
	_test_route_bounds()
	var graph:=FakeNetwork.new()
	# Two alternatives connect the same roads. The longer path occurs first
	# in the adjacency array to prove routing is based on length, not order.
	add_edge(graph,0,[Vector2(0,0),Vector2(20,0)],[2,1])
	add_edge(graph,1,[Vector2(20,0),Vector2(80,0)],[3])
	add_edge(graph,2,[Vector2(20,0),Vector2(20,80),Vector2(80,80),Vector2(80,0)],[3])
	add_edge(graph,3,[Vector2(80,0),Vector2(100,0)])
	var planner: Variant = make_planner(graph,["START","SHORT","DETOUR","FINISH"])
	var shortest: Dictionary=planner.plan(Vector2(5,0),Vector2(95,0),Vector2.RIGHT,"START","FINISH")
	check("chooses_shorter_leg_not_first_junction",shortest.get("edges",[])==[0,1,3],shortest.get("edges",[]))
	check("uses_exact_partial_start_finish_edges",absf(float(shortest.get("length_m",0))-90.0)<.1,shortest.get("length_m",0))
	check("every_turn_is_a_legal_graph_successor",valid_chain(graph,shortest))
	check("lane_only_route_contains_no_cross_country_segment",shortest.get("points_m",PackedVector2Array()).size()>=4)
	# Eight nearer but disconnected lane candidates cannot hide the ninth.
	var many:=FakeNetwork.new()
	for i in 8:add_edge(many,i,[Vector2(0,i),Vector2(25,i)])
	add_edge(many,8,[Vector2(0,8),Vector2(25,8)],[9])
	add_edge(many,9,[Vector2(25,8),Vector2(195,8)],[10])
	add_edge(many,10,[Vector2(195,8),Vector2(215,8)])
	var names: Array[String]=[]
	for i in many.edges.size():names.append("Road %d"%i)
	var multi: Variant = make_planner(many,names)
	var reachable: Dictionary=multi.plan(Vector2(0,0),Vector2(210,8))
	check("searches_past_six_disconnected_nearby_lanes",not reachable.is_empty() and int(reachable.edges[0])==8,reachable.get("edges",[]))
	check("connected_route_follows_authorized_edges",valid_chain(many,reachable))
	# A one-way lane cannot be followed backwards to save distance.
	var one_way:=FakeNetwork.new()
	add_edge(one_way,0,[Vector2(0,0),Vector2(100,0)])
	var single: Variant = make_planner(one_way,["ONE WAY"])
	check("same_directed_lane_traverses_partially_forward",
		single.plan(Vector2(20,0),Vector2(80,0)).get("edges",[])==[0])
	check("no_reverse_drive_or_illegal_u_turn",
		single.plan(Vector2(90,0),Vector2(10,0)).is_empty())
	# Explicitly report the off-road last stretch instead of drawing an
	# invented driving shortcut straight across terrain or structures.
	var offroad: Dictionary=single.plan(Vector2(20,0),Vector2(80,18))
	check("offroad_destination_stays_on_real_road",
		not offroad.is_empty() and (offroad.points_m as PackedVector2Array)[-1].distance_to(Vector2(80,0))<.01)
	check("offroad_leg_distance_is_reported",absf(float(offroad.get("access_distance_m",-1))-18)<.1,
		offroad.get("access_distance_m",-1))
	# When the closest local road is isolated, widen the search but still
	# require legal graph continuity rather than jumping between networks.
	var alternate:=FakeNetwork.new()
	add_edge(alternate,0,[Vector2(0,0),Vector2(20,0)])
	add_edge(alternate,1,[Vector2(0,80),Vector2(200,80)])
	var fallback: Variant = make_planner(alternate,["ISOLATED","CONNECTED"])
	var expanded: Dictionary=fallback.plan(Vector2(0,0),Vector2(190,80))
	check("farther_connected_road_found_after_local_search_fails",
		not expanded.is_empty() and expanded.get("edges",[])==[1],expanded.get("edges",[]))
	check("far_road_access_distance_is_not_hidden",
		absf(float(expanded.get("start_access_distance_m",0))-80)<.1)
	# Do not declare arrival on a disconnected destination road by ending a
	# long way away and pretending the last off-road gap is driveable.
	var remote:=FakeNetwork.new()
	add_edge(remote,0,[Vector2(0,0),Vector2(200,0)])
	add_edge(remote,1,[Vector2(200,100),Vector2(220,100)])
	var remote_planner: Variant = make_planner(remote,["CONNECTED","REMOTE"])
	var unreachable: Dictionary=remote_planner.plan(Vector2(0,0),Vector2(215,100))
	check("no_remote_offroad_finish_disguised_as_a_short_route",unreachable.is_empty())

	# Player GPS includes actual partial junction links rather than snapping
	# from the middle of an intersection back to its approach or across it.
	var junction:=FakeNetwork.new()
	add_edge(junction,0,[Vector2(0,0),Vector2(20,0)],[1])
	add_edge(junction,0,[Vector2(20,0),Vector2(30,0)],[2])
	junction.edges[1].connector=true
	add_edge(junction,1,[Vector2(30,0),Vector2(100,0)])
	var junction_planner:Variant=make_planner(junction,["Approach","Exit"])
	var from_junction:Dictionary=junction_planner.plan_waypoint(Vector2(25,0),Vector2(80,0),Vector2.RIGHT,0,0,0,1)
	check("starts_at_actual_partial_junction_link",from_junction.get("edges",[])==[1,2] and absf(float(from_junction.get("distance_cost_m",0))-55.0)<.01,from_junction)
	var to_junction:Dictionary=junction_planner.plan_waypoint(Vector2(5,0),Vector2(25,0),Vector2.RIGHT)
	check("ends_at_actual_partial_junction_link",to_junction.get("edges",[])==[0,1] and is_equal_approx(float(to_junction.get("distance_cost_m",0)),20.0),to_junction)

	var ramp:=FakeNetwork.new()
	add_edge(ramp,0,[Vector2(0,0),Vector2(100,0)])
	ramp.edges[0].start_height_m=0.0;ramp.edges[0].end_height_m=6.0
	var ramps:Variant=make_planner(ramp,["Ramp"])
	var ascending:Dictionary=ramps.plan_waypoint(Vector2(65,0),Vector2(90,0),Vector2.RIGHT,0,1)
	check("ramp_projection_searches_nearest_valid_layer_not_only_nearest_xy",not ascending.is_empty() and absf(float(ascending.start_access_distance_m)-15.0)<.01 and absf(float(ascending.spans[0].begin)/20.0-50.0)<.01,ascending)
	var height:=preload("res://scripts/world/road_elevation.gd")
	check("ramp_partial_start_stays_in_requested_ground_layer",not ascending.is_empty() and height.layer_for_height(height.edge_height_at(ramp.edges[0],ascending.spans[0].begin))==0)
	ramp.edges[0].start_height_m=6.0;ramp.edges[0].end_height_m=0.0
	var descending:Dictionary=ramps.plan_waypoint(Vector2(35,0),Vector2(80,0),Vector2.RIGHT,0,0)
	check("descending_ramp_projection_preserves_layer",not descending.is_empty() and absf(float(descending.start_access_distance_m)-15.0)<.01 and height.layer_for_height(height.edge_height_at(ramp.edges[0],descending.spans[0].begin))==0,descending)

	var directional:=FakeNetwork.new()
	add_edge(directional,0,[Vector2(0,0),Vector2(100,0)])
	add_edge(directional,0,[Vector2(100,1),Vector2(0,1)])
	var directed:Variant=make_planner(directional,["Same road"])
	check("moving_on_contact_road_does_not_initially_snap_backwards",directed.plan_waypoint(Vector2(90,0),Vector2(10,1),Vector2.RIGHT,0,0,0,0,true).is_empty())
	var stopped:Dictionary=directed.plan_waypoint(Vector2(90,0),Vector2(10,1),Vector2.ZERO,0,0,0,0,false)
	check("stopped_driver_can_choose_shortest_directed_lane",not stopped.is_empty() and stopped.edges==[1],stopped)
	var access_only:Dictionary=single.plan_waypoint(Vector2(30,0),Vector2(30,18))
	check("zero_road_length_preserves_explicit_access_anchor",not access_only.is_empty() and access_only.points_m.size()==1 and is_equal_approx(float(access_only.distance_cost_m),18.0),access_only)
	check("waypoint_preserves_no_remote_offroad_finish",remote_planner.plan_waypoint(Vector2(0,0),Vector2(215,100)).is_empty())

	var contacted:=FakeNetwork.new()
	add_edge(contacted,0,[Vector2(0,0),Vector2(20,0)],[1])
	add_edge(contacted,1,[Vector2(20,0),Vector2(20,80),Vector2(80,80),Vector2(80,0)],[2])
	add_edge(contacted,2,[Vector2(80,0),Vector2(100,0)])
	add_edge(contacted,3,[Vector2(5,4),Vector2(80,0)],[2])
	var contact_planner:Variant=make_planner(contacted,["Contact","Detour","Goal","Other road"])
	var actual_contact:Dictionary=contact_planner.plan_waypoint(Vector2(5,0),Vector2(95,0),Vector2.RIGHT,0,0,0,2)
	var free_access:Dictionary=contact_planner.plan_waypoint(Vector2(5,0),Vector2(95,0),Vector2.RIGHT)
	check("actual_contact_is_not_replaced_by_parallel_road_shortcut",actual_contact.get("edges",[])==[0,1,2] and free_access.get("edges",[])==[3,2] and float(actual_contact.distance_cost_m)>float(free_access.distance_cost_m),[actual_contact.get("edges",[]),free_access.get("edges",[])])

	print("WAYPOINT SHORTEST PATHS: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
