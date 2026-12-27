extends SceneTree
var failures: Array[String] = []
const Clip = preload("res://scripts/world/road_marking_clip.gd")
const Furniture = preload("res://scripts/world/junction_furniture.gd")

func _initialize() -> void:
	call_deferred("run")

func check(name: String, passed: bool, details: Variant = "") -> void:
	print("%s %s %s"%["PASS" if passed else "FAIL",name,details])
	if not passed: failures.append(name)

func v(p: Array) -> Vector2:
	return Vector2(float(p[0]),float(p[1]))

func footprint_conflicts(data: Dictionary) -> Array:
	var conflicts: Array=[]
	for i in data.junctions.size():
		var j: Dictionary=data.junctions[i]
		var polygon:=PackedVector2Array()
		for raw in j.polygon:polygon.append(v(raw))
		for index in data.props.size():
			var prop: Dictionary=data.props[index]
			if not prop.solid or v(prop.p).distance_to(v(j.p))>float(j.radius)+float(prop.radius):continue
			var size:=v(prop.get("size",[float(prop.radius)*2.0,float(prop.radius)*2.0]))*.5
			var footprint:=PackedVector2Array()
			for corner in [Vector2(-size.x,-size.y),Vector2(size.x,-size.y),Vector2(size.x,size.y),Vector2(-size.x,size.y)]:
				footprint.append(v(prop.p)+Vector2(corner).rotated(float(prop.get("angle",0.0))))
			if not Geometry2D.intersect_polygons(polygon,footprint).is_empty():conflicts.append([i,index])
	return conflicts

func run() -> void:
	var roads=preload("res://scripts/world/coast_roads.gd")
	var city:={"kind":"local","surface":"ASPHALT"}
	check("only connect painted urban edges",roads.painted_urban_edge(city) and not roads.painted_urban_edge(city.merged({"markings":false})) and not roads.painted_urban_edge(city.merged({"sidewalk_width_m":0.0})) and not roads.painted_urban_edge({"kind":"local","surface":"DIRT"}) and not roads.painted_urban_edge({"kind":"alley"}))
	var turn:=PackedVector2Array([Vector2.ZERO,Vector2(44,0),Vector2(44,0),Vector2(65,12),Vector2(88,64)])
	for pair in [[70.0,0.0],[0.0,62.0],[52.0,87.0]]:
		var ribbon:Dictionary=roads.taper_geometry(turn,pair[0],pair[1])
		var sound:bool=ribbon.points.size()==24 and ribbon.indices.size()==90 and ribbon.colors.size()==24
		for index in ribbon.indices:sound=sound and index>=0 and index<24 and ribbon.points[index].is_finite()
		check("continuous mixed sidewalk "+str(pair),sound and is_equal_approx(ribbon.points[4].length(),pair[0]) and is_equal_approx(ribbon.points[22].distance_to(turn[-1]),pair[1]) and (ribbon.colors[0].a==0)==(pair[0]==0) and (ribbon.colors[-2].a==0)==(pair[1]==0))
	check("no pavement for vanished or collapsed paths",roads.taper_geometry(turn,0,0).is_empty() and roads.taper_geometry(PackedVector2Array([Vector2.ZERO,Vector2.ZERO]),10,30).is_empty())

	# Explicit draw height on scenery alleys must not put their pavement
	# on top of a connected street; independent overpasses stay untouched.
	var ordering_roads:Dictionary={
		0:{"kind":"local","editor_draw_order":1},
		1:{"kind":"alley","editor_draw_order":3},
		2:{"kind":"local","editor_draw_order":0},
		3:{"kind":"alley","editor_draw_order":2},
		4:{"kind":"alley","editor_draw_order":-2},
		5:{"kind":"alley","editor_draw_order":4}}
	var ordering_junctions:Array=[{"roads":[0,1],"alley_access":true},
		{"roads":[2,3],"alley_access":true},{"roads":[0,4],"alley_access":true},
		{"roads":[2,5],"alley_access":true,"road_layer":1}]
	var order:Dictionary=roads.visual_road_orders(ordering_junctions,ordering_roads)
	check("connected_only_at_grade_alley_is_drawn_below_or_before_main_street",
		order=={0:1,1:0,2:0,3:-1,4:-2,5:4},order)
	check("alley_order_does_not_mutate_authored_height",ordering_roads[1].editor_draw_order==3)
	var corner:=PackedVector2Array([Vector2(0,0),Vector2(100,0),Vector2(100,100)])
	var mesh:Dictionary=roads.taper_geometry(corner,40.0,40.0)
	var outside:=not mesh.is_empty()
	for p in mesh.points:
		outside=outside and (p.y<=.01 or p.x>=99.99)
	check("corner_walk_is_outward_only_even_when_widths_are_equal",outside)
	# A diagonal/short approach can place its nominal signal/crosswalk on
	# a different branch. Exercise real segment footprints, not just radius.
	var branch_roads: Array=[
		{"width":12.0,"points":[[-30,0],[40,0]]},
		{"width":12.0,"points":[[0,0],[30,20]]}]
	var junction:Dictionary={"roads":[0,1],"polygon":[[-6,-6],[12,-6],[15,9],[-6,6]]}
	var acute_arm:Dictionary={"road":1,"p":[6,4],"direction":[.83205,.5547],"width":12.0}
	check("acute_crosswalk_overlapping_another_approach_is_rejected",
		not Furniture.clear_of_other_approaches(junction,branch_roads,1,PackedVector2Array([Vector2(6,4),Vector2(5,-1)])))
	check("clear_distant_approach_can_keep_lane_paint",
		Furniture.clear_of_other_approaches(junction,branch_roads,1,PackedVector2Array([Vector2(26,20),Vector2(30,15)])))
	var pole:=Furniture.pole_anchor(junction,acute_arm,branch_roads,1.4)
	check("fixture_does_not_land_in_another_lane_or_junction",not pole.is_finite() or (not Furniture._road_contains(branch_roads[0],pole,.16) and not Furniture._road_contains(branch_roads[1],pole,.16)))
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"))
	preload("res://scripts/world/road_width_adaptation.gd").adapt(data)
	var before: Dictionary=data.duplicate(true)
	preload("res://scripts/world/junction_corner_geometry.gd").repair_world(data)
	var invalid: Array = []
	var uncontrolled: Array = []
	for i in data.junctions.size():
		var j: Dictionary = data.junctions[i]
		var polygon := PackedVector2Array()
		for p in j.polygon: polygon.append(v(p))
		if Geometry2D.triangulate_polygon(polygon).is_empty():
			invalid.append([i,j.p,j.roads])
		if j.approaches.size()>=3:
			var controls := 0
			for arm in j.approaches:
				if arm.control in ["stop","yield"]: controls+=1
			if controls==0: uncontrolled.append(i)
	check("all_junctions_have_valid_pavement",invalid.is_empty(),invalid)
	check("intersections_have_explicit_priority",uncontrolled.is_empty(),uncontrolled)
	var missed: Array = []
	for crossing in data.road_crossings:
		var p := v(crossing.p)
		var covered := false
		for j in data.junctions:
			if j.roads.has(crossing.roads[0]) and j.roads.has(crossing.roads[1]) and p.distance_to(v(j.p))<3.01:
				covered=true
				break
		if not covered:
			var directions: Array[Vector2] = []
			for id in crossing.roads:
				var road: Dictionary = data.roads[int(id)]
				if p.distance_to(v(road.points[0]))<.2: directions.append((v(road.points[1])-p).normalized())
				elif p.distance_to(v(road.points[-1]))<.2: directions.append((v(road.points[-2])-p).normalized())
			if directions.size()!=2 or directions[0].dot(directions[1])>-.94: missed.append(crossing)
	check("every_crossing_or_T_join_has_junction_geometry",missed.is_empty(),missed)
	var untrimmed: Array = []
	for i in data.junctions.size():
		for arm in data.junctions[i].approaches:
			# Access mouths intentionally preserve the main road centerline.
			# The actual side-specific apron is checked below.
			if bool(data.junctions[i].get("alley_access",false)):continue
			var covered := false
			for gap in data.roads[int(arm.road)].marking_gaps:
				if float(gap[0])<=float(arm.station) and float(gap[1])>=float(arm.station): covered=true
			if not covered: untrimmed.append([i,arm.road])
	check("every_approach_has_a_paint_exclusion",untrimmed.is_empty(),untrimmed)
	# Compare exact physical footprints against the original authored
	# apron and the repaired apron. Retaining legacy authored objects is
	# required; a repair must never introduce a new intersection conflict.
	var before_conflicts:=footprint_conflicts(before)
	var after_conflicts:=footprint_conflicts(data)
	var new_conflicts: Array=after_conflicts.filter(func(value):return not before_conflicts.has(value))
	check("corner_repair_introduces_no_new_solid_scenery_conflict",new_conflicts.is_empty(),new_conflicts)
	print("AUTHORED FIXTURE existing footprint conflicts: ",after_conflicts)
	# Synthetic non-overlapping and obstructed props make the predicate
	# testable without pretending the preserved user archive is obstruction-free.
	var demo={"junctions":[{"p":[0,0],"radius":20,"polygon":[[-8,-8],[8,-8],[8,8],[-8,8]]}],"props":[{"p":[20,20],"radius":2,"size":[3,3],"solid":true,"angle":0,"kind":"house"},{"p":[6,0],"radius":2,"size":[6,3],"solid":true,"angle":0,"kind":"house"}]}
	check("actual_footprint_clearance_detects_only_overlapping_prop",footprint_conflicts(demo)==[[0,1]])
	var alley_path:=PackedVector2Array([Vector2(100,180),Vector2(100,0)])
	var apron: Array=roads.alley_access_polygons(PackedVector2Array([Vector2(0,0),Vector2(200,0)]),100.0,40.0,[{"line":alley_path,"width":30.0}])
	var local_apron:=not apron.is_empty()
	for patch in apron:
		for vertex in patch:local_apron=local_apron and absf(vertex.x-100.0)<=15.1 and vertex.y>=32.0
	check("alley_clears_near_side_without_erasing_centerline",local_apron)
	var path := PackedVector2Array([Vector2.ZERO,Vector2(100,0),Vector2(200,0),Vector2(300,0)])
	var pieces := Clip.parts(path,0,[[3.0,8.0],[10.0,11.0]])
	check("markings_stop_before_and_resume_after_gaps",pieces.size()==3 and pieces[0].path[-1].is_equal_approx(Vector2(60,0)) and pieces[1].path[0].is_equal_approx(Vector2(160,0)) and pieces[1].path[-1].is_equal_approx(Vector2(200,0)) and pieces[2].path[0].is_equal_approx(Vector2(220,0)))
	check("dash_phase_survives_clipping",pieces.size()==3 and is_equal_approx(float(pieces[1].phase),160) and is_equal_approx(float(pieces[2].phase),220))
	var inside := Clip.parts(path,100,[[0.0,30.0]])
	check("paint_fully_inside_junction_is_removed",inside.is_empty())
	var valid_yield:=true
	for direction in [Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP,Vector2(1,1).normalized(),Vector2(-1,.1).normalized()]:
		var triangle:=Furniture.yield_triangle(direction,.24,20.0)
		valid_yield=valid_yield and triangle.size()==3 and Geometry2D.triangulate_polygon(triangle).size()==3
		if triangle.size()==3:
			valid_yield=valid_yield and absf((triangle[1]-triangle[0]).cross(triangle[2]-triangle[0]))>1.0
	check("yield_triangles_are_valid_local_geometry",valid_yield)
	check("degenerate_yield_directions_are_rejected",Furniture.yield_triangle(Vector2.ZERO,.24,20.0).is_empty() and Furniture.yield_triangle(Vector2.RIGHT,0.0,20.0).is_empty())
	print("JUNCTION TESTS: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
