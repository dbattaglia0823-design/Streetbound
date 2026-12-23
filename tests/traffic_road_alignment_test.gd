extends SceneTree
const Network=preload("res://scripts/world/traffic_network.gd")
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
const Preview=preload("res://scripts/dev/native_traffic_preview.gd")
var failures: Array[String]=[]
var junction_grid: Dictionary={}
var archive: Dictionary

func _initialize() -> void:call_deferred("run")
func check(label: String, ok: bool, detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func point(p: Array) -> Vector2:return Vector2(p[0],p[1])

func paved(p: Vector2) -> bool:
	var cell:=Vector2i((p/float(archive.surface_cell)).floor())
	for index in archive.surface_index.get("%d,%d"%[cell.x,cell.y],[]):
		var segment: Dictionary=archive.segments[int(index)]
		var road: Dictionary=archive.roads[int(segment.road)]
		if str(road.surface) in ["DIRT","GRAVEL","SAND"] and not bool(road.get("traffic_enabled",false)):continue
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,point(segment.a),point(segment.b)))<=float(road.width)*.5+.05:return true
	for polygon in junction_grid.get(cell,[]):
		if Geometry2D.is_point_in_polygon(p,polygon):return true
	return false

func run() -> void:
	archive=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"))
	preload("res://scripts/world/road_width_adaptation.gd").adapt(archive)
	preload("res://scripts/world/junction_corner_geometry.gd").repair_world(archive)
	for junction in archive.junctions:
		var polygon:=PackedVector2Array()
		var bounds:=Rect2(point(junction.p),Vector2.ZERO)
		for p in junction.polygon:polygon.append(point(p));bounds=bounds.expand(point(p))
		var begin:=Vector2i((bounds.position/float(archive.surface_cell)).floor())
		var end:=Vector2i((bounds.end/float(archive.surface_cell)).floor())
		for x in range(begin.x,end.x+1):
			for y in range(begin.y,end.y+1):
				var cell:=Vector2i(x,y)
				if not junction_grid.has(cell):junction_grid[cell]=[]
				junction_grid[cell].append(polygon)
	var network:=Network.new()
	var start:=Time.get_ticks_msec()
	network.build(archive)
	print("NETWORK BUILD ms=",Time.get_ticks_msec()-start)
	var outside: Array=[];var samples:=0;var discontinuities:=0;var inside_stubs:=0
	for edge in network.edges:
		if not bool(edge.connector) and int(edge.start_j)>=0 and int(edge.start_j)==int(edge.end_j):inside_stubs+=1
		for next in edge.next:
			if Vector2(edge.points[-1]).distance_to(network.edges[int(next)].points[0])>.15:discontinuities+=1
		for i in range(1,edge.points.size()):
			var a: Vector2=edge.points[i-1]/20;var b: Vector2=edge.points[i]/20
			var steps:=maxi(1,ceili(a.distance_to(b)/2))
			for step in steps:
				var at:=a.lerp(b,float(step)/steps)
				var side:=Vector2(-(b-a).y,(b-a).x).normalized()*.95
				for p in [at,at+side,at-side]:
					samples+=1
					if not paved(p) and outside.size()<20:outside.append({"edge":edge.id,"point":p,"turn":edge.get("turn","lane")})
	check("all_current_traffic_paths_and_body_width_stay_on_real_pavement",outside.is_empty(),{"samples":samples,"outside":outside})
	check("all_lane_to_turn_connections_are_continuous",discontinuities==0,discontinuities)
	check("all_current_legal_turns_fit_without_dropping_connections",network.rejected_connector_count==0,network.rejected_connector_count)
	check("junction_centers_never_create_duplicate_internal_road_lanes",inside_stubs==0,inside_stubs)
	var terminals_avoided:=true
	for edge in network.edges:
		if edge.next.is_empty():terminals_avoided=terminals_avoided and not bool(edge.through_route)
	check("terminal_branches_are_excluded_from_ambient_through_traffic",terminals_avoided)
	for count in [1,2,3,4,5,6]:
		var road: Dictionary={"lanes":count,"width":18.0}
		var layout:=Lanes.layout(road);var valid:=true
		for direction in [1,-1]:
			for lane in int(layout.forward if direction>0 else layout.reverse):
				valid=valid and absf(Lanes.lane_offset(road,direction,lane))<=9-float(layout.width)*.49
		check("lane_centers_fit_%d_authored_lanes"%count,valid)
	var loop: Array=[]
	for i in 49:
		var p:=Vector2(200,200)+Vector2.from_angle(float(i)/48*TAU)*35
		loop.append([p.x,p.y])
	var circle:=Network.new()
	circle.build({"roads":[{"kind":"local","surface":"ASPHALT","name":"Loop","start":"same","end":"same","width":10,"lanes":2,"points":loop}],"junctions":[]})
	check("closed_road_traffic_continues_without_dead_end_or_fake_turn",circle.edges.size()==2 and circle.edges[0].next.has(0) and circle.edges[1].next.has(1))
	var loop_doc: Array=[]
	var loop_points: Array=[]
	for point in loop:loop_points.append({"x":point[0],"y":point[1]})
	loop_doc.append({"id":"road-0","name":"Closed main road","roadClass":"city","surface":"asphalt","width":10,"lanes":2,"smooth":false,"points":loop_points})
	loop_doc.append({"id":"road-1","name":"Seam branch","roadClass":"city","surface":"asphalt","width":10,"lanes":2,"smooth":false,"points":[{"x":285,"y":200},{"x":235,"y":200}]})
	var seam_data:=Preview.build_data({"roads":[]},loop_doc,[])
	check("closed_road_preview_has_three_approaches_at_seam",seam_data.junctions.size()==1 and seam_data.junctions[0].approaches.size()==3)
	var mixed_doc: Array=[{"id":"road-0","name":"Paved","roadClass":"city","surface":"asphalt","width":10,"lanes":2,"smooth":false,"points":[{"x":100,"y":100},{"x":200,"y":100}]},{"id":"road-1","name":"Dirt","roadClass":"country","surface":"dirt","width":12,"lanes":2,"smooth":false,"points":[{"x":200,"y":100},{"x":300,"y":130}]}]
	var mixed_data:=Preview.build_data({"roads":[]},mixed_doc,[])
	var mixed: Dictionary=mixed_data.junctions[0] if mixed_data.junctions.size()==1 else {}
	check("mixed_surface_preview_meets_at_identical_seam",bool(mixed.get("road_end_join",false)) and mixed.road_end_halves[0][2]==mixed.road_end_halves[1][3] and mixed.road_end_halves[0][3]==mixed.road_end_halves[1][2])
	var road_doc: Array=[{"id":"road-0","name":"Main","roadClass":"city","surface":"asphalt","width":12,"lanes":2,"smooth":false,"points":[{"x":100,"y":200},{"x":500,"y":200}]},
		{"id":"road-1","name":"Side","roadClass":"city","surface":"asphalt","width":10,"lanes":2,"smooth":false,"points":[{"x":300,"y":100},{"x":300,"y":200}]}]
	var draft:=Preview.build_data({"roads":[]},road_doc,[])
	var edited:=Network.new();edited.build(draft)
	var lane_count:=0
	for edge in edited.edges:
		if not bool(edge.connector):lane_count+=1
	check("new_t_junction_has_only_external_lanes_and_all_six_turns",lane_count==6 and edited.connector_count-edited.turnaround_count==6,[lane_count,edited.connector_count,edited.turnaround_count])
	check("json_numeric_ids_keep_the_same_junction_topology",_json_topology(draft)==edited.edges.size())
	var alley_data: Dictionary=draft.duplicate(true)
	alley_data.roads[1].kind="alley"
	var ambient:=Network.new();ambient.build(alley_data)
	var police:=Network.new();police.build(alley_data,false,true)
	var navigation:=Network.new();navigation.build(alley_data,true)
	check("ambient_has_no_alley_lanes_or_turns",not ambient.edges.is_empty() and ambient.edges.all(func(edge: Dictionary)->bool:return int(edge.road)!=1 and edge.next.all(func(id: int)->bool:return int(ambient.edges[id].road)!=1)))
	check("police_and_player_navigation_keep_alley_lanes",police.edges.any(func(edge: Dictionary)->bool:return int(edge.road)==1 and not bool(edge.connector)) and navigation.edges.any(func(edge: Dictionary)->bool:return int(edge.road)==1 and not bool(edge.connector)))
	check("police_can_turn_into_connected_alley",police.edges.any(func(edge: Dictionary)->bool:return int(edge.road)==0 and edge.next.any(func(id: int)->bool:return int(police.edges[id].road)==1 or police.edges[id].next.any(func(next_id: int)->bool:return int(police.edges[next_id].road)==1))))
	check("all_three_t_junction_dead_ends_allow_safe_turnarounds",edited.turnaround_count==3,edited.turnaround_count)
	var dead_road: Dictionary={"kind":"local","surface":"ASPHALT","name":"Cul-de-sac","start":"a","end":"b","width":12,"lanes":2,"points":[[100,100],[200,100],[300,100]]}
	var dead_graph:=Network.new()
	dead_graph.build({"roads":[dead_road],"junctions":[]})
	check("two_way_dead_end_routes_continue_in_both_directions",dead_graph.turnaround_count==2 and dead_graph.edges.all(func(e: Dictionary)->bool:return bool(e.through_route) and not e.next.is_empty()),dead_graph.turnaround_count)
	var legal_turns:=true
	for edge in dead_graph.edges:
		if str(edge.get("turn",""))!="u_turn":continue
		var target: Dictionary=dead_graph.edges[int(edge.target_lane)]
		legal_turns=legal_turns and int(target.direction)==-int(edge.direction) and edge.points[-1].distance_to(target.points[0])<.15 and float(edge.speed_px)<=40.0
		for i in edge.points.size():
			var at: Vector2=edge.points[i]/20.0
			var tangent: Vector2=(edge.points[mini(i+1,edge.points.size()-1)]-edge.points[maxi(0,i-1)]).normalized()
			for longitudinal in [-2.7,2.7]:
				for lateral in [-1.05,1.05]:
					var corner: Vector2=at+tangent*float(longitudinal)+tangent.orthogonal()*float(lateral)
					legal_turns=legal_turns and Rect2(Vector2(100,94),Vector2(200,12)).has_point(corner)
	check("turnaround_entire_car_stays_inside_pavement_and_exits_opposite_lane",legal_turns and dead_graph.turnaround_count==2)
	var narrow: Dictionary=dead_road.duplicate(true)
	narrow.width=3.0
	dead_graph.build({"roads":[narrow],"junctions":[]})
	check("unsafe_narrow_dead_end_is_not_given_fake_turn",dead_graph.turnaround_count==0)
	var connected: Dictionary=dead_road.duplicate(true)
	connected.start="b";connected.end="c";connected.points=[[300,100],[400,100],[500,100]]
	dead_graph.build({"roads":[dead_road,connected],"junctions":[]})
	check("shared_endpoint_never_gets_a_dead_end_turn",dead_graph.turnaround_count==2 and dead_graph.edges.all(func(e: Dictionary)->bool:return str(e.get("turnaround_key",""))!="b"))
	var ramp: Dictionary={"kind":"onramp","surface":"ASPHALT","name":"Two-way tunnel ramp","start":"a","end":"b","width":12,"lanes":2,"points":[[100,100],[250,100]],"elevation":{"start_layer":0,"end_layer":-1}}
	var ramp_graph:=Network.new();ramp_graph.build({"roads":[ramp],"junctions":[]})
	check("two_lane_ramp_has_both_directions",ramp_graph.edges.size()==2 and ramp_graph.edges.any(func(e: Dictionary)->bool:return int(e.direction)==1) and ramp_graph.edges.any(func(e: Dictionary)->bool:return int(e.direction)==-1))
	ramp.lanes=1;ramp_graph.build({"roads":[ramp],"junctions":[]})
	check("one_lane_ramp_stays_directional",ramp_graph.edges.size()==1 and int(ramp_graph.edges[0].direction)==1)
	var wide_doc: Array=[{"id":"road-0","name":"Wide","roadClass":"highway","surface":"asphalt","width":18,"lanes":6,"smooth":false,"points":[{"x":100,"y":200},{"x":500,"y":200}]},
		{"id":"road-1","name":"Narrow","roadClass":"highway","surface":"asphalt","width":18,"lanes":2,"smooth":false,"points":[{"x":900,"y":200},{"x":500,"y":200}]}]
	var transition_data:=Preview.build_data({"roads":[]},wide_doc,[])
	var transition_net:=Network.new();transition_net.build(transition_data)
	check("lane_count_change_with_same_width_is_a_transition",transition_data.junctions.size()==1 and str(transition_data.junctions[0].control)=="lane_transition")
	var narrow_merges:=0;var expansions:=0;var legal:=true
	for edge in transition_net.edges:
		if not bool(edge.get("lane_transition",false)):continue
		var receiver: Dictionary=transition_net.edges[int(edge.next[0])]
		legal=legal and int(edge.signal_count)==0 and int(edge.road)!=int(receiver.road)
		for p in edge.points:
			legal=legal and (p.y>200*20 if int(edge.road)==0 else p.y<200*20)
		if int(edge.road)==0:
			narrow_merges+=1
			legal=legal and str(edge.control)==("none" if int(edge.lane)==0 else "yield")
		else:expansions+=1
	check("all_directional_lanes_merge_or_expand_without_crossing_median",legal and narrow_merges==3 and expansions==3,[narrow_merges,expansions])
	var corner:=Network.new()
	corner.build({"roads":[{"name":"Hairpin","kind":"mountain","surface":"ASPHALT","width":10,"lanes":2,"start":"a","end":"b","points":[[100,100],[130,100],[140,110],[140,125],[130,135],[100,135]]}],"junctions":[]})
	check("tight_curves_limit_speed_before_the_corner",corner.curve_speed_limit(0,28*20,35/3.6*20)<35/3.6*20)
	print("TRAFFIC ROAD ALIGNMENT: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)

func _json_topology(data: Dictionary) -> int:
	var graph:=Network.new();graph.build(JSON.parse_string(JSON.stringify(data)))
	return graph.edges.size()
