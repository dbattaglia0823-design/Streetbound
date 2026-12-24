extends "res://tests/crown_harbor_drive_test.gd"
## Native four-lane perimeter proof. Mainline cycle is derived solely from
## the actual directed lane graph; every driven leg follows legal connected
## lane samples. After the initial pose in each direction, no teleports.
## Default: graph, both access legs, ambient traffic, both graded causeway legs.
## --full-loop enables the longer 25-km clockwise/counterclockwise physical QA.
const PreciseDriver=preload("res://tests/helpers/native_precise_route_driver.gd")
const Prefix="Crown Harbor Ring — "
const Order=["West straight","Northwest curve","Northern expressway","Northeast curve","East approach","North causeway ramp","Crown Bay causeway","South causeway ramp","Southern expressway","Southwest curve"]
var ring_ids:Array[int]=[]
var ring_names:Array[String]=[]
func ring_ids_for(names:Array)->Array[int]:
	var result:Array[int]=[]
	for name in names:
		var found:=-1
		for i in world.data.roads.size():
			if str(world.data.roads[i].name)==Prefix+str(name):found=i;break
		if found<0:return []
		result.append(found)
	return result
func perimeter_length()->float:
	var distance:=0.0
	for id in ring_ids:
		var path:=road_path(id)
		for i in range(1,path.size()):distance+=path[i-1].distance_to(path[i])
	return distance
func ring_cycle(net:RefCounted,dir:int,lane:int)->Array[int]:
	var ids:=ring_ids.duplicate()
	if dir<0:
		ids.reverse();ids.push_front(ids.pop_back())
	var first:=-1;var longest:=0.0
	for edge in net.edges:
		if int(edge.road)==ids[0] and int(edge.direction)==dir and int(edge.lane)==lane and not bool(edge.connector) and float(edge.length_px)>longest:
			first=int(edge.id);longest=float(edge.length_px)
	if first<0:return []
	var start:=Vector2i(first,0);var final:=Vector2i(first,ids.size())
	var queue:Array[Vector2i]=[start];var parents:Dictionary={start:start};var cursor:=0
	while cursor<queue.size():
		var state:Vector2i=queue[cursor];cursor+=1
		if state==final:break
		var edge:Dictionary=net.edges[state.x]
		for raw in edge.next:
			var target:Dictionary=net.edges[int(raw)]
			if not ids.has(int(target.road)) or int(target.direction)!=dir or str(target.get("turn",""))=="u_turn":continue
			var progression:=state.y
			if int(target.road)!=int(edge.road):
				if progression>=ids.size() or int(target.road)!=ids[(progression+1)%ids.size()]:continue
				progression+=1
			var key:=Vector2i(int(raw),progression)
			if parents.has(key):continue
			parents[key]=state;queue.append(key)
	if not parents.has(final):return []
	var path:Array[int]=[];var current:=final
	while current!=start:path.push_front(current.x);current=parents[current]
	path.push_front(start.x)
	return path
func cycle_points(net:RefCounted,ids:Array[int])->PackedVector2Array:
	var points:=PackedVector2Array()
	for i in ids.size():
		var edge:Dictionary=net.edges[ids[i]]
		if i>0 and not net.edges[ids[i-1]].next.has(ids[i]):return PackedVector2Array()
		var path:PackedVector2Array=edge.points
		if not points.is_empty() and points[-1].distance_to(path[0]/PPM)>.2:return PackedVector2Array()
		for k in (1 if i==ids.size()-1 else path.size()):
			var point:=path[k]/PPM
			if points.is_empty() or points[-1].distance_to(point)>.005:points.append(point)
	return points
func length_m(path:PackedVector2Array)->float:
	var total:=0.0
	for i in range(1,path.size()):total+=path[i-1].distance_to(path[i])
	return total
func inspect_ring(net:RefCounted,label:String,minimum_length:float)->Array:
	var cycles:Array=[]
	for dir in [1,-1]:
		for lane in [0,1]:
			var edge_ids:=ring_cycle(net,dir,lane);var points:=cycle_points(net,edge_ids)
			var visited:Dictionary={}
			for id in edge_ids:visited[int(net.edges[id].road)]=true
			var distance:=length_m(points)
			var valid:=points.size()>2 and points[0].distance_to(points[-1])<.2 and visited.size()==ring_ids.size() and distance>=minimum_length*.94 and distance<=minimum_length*1.09
			check("legal_directed_closed_"+label+"_dir_%d_lane_%d"%[dir,lane],valid,[distance,visited.size(),edge_ids.size(),points.size(),minimum_length])
			if lane==1 and valid:cycles.append({"dir":dir,"path":points,"distance":distance})
	return cycles
func inspect_access(net:RefCounted,label:String)->void:
	var accesses:Array[int]=[];var details:Dictionary={}
	for id in world.data.roads.size():
		var road:Dictionary=world.data.roads[id]
		if str(road.name).begins_with(Prefix) and not ring_ids.has(id):accesses.append(id)
	for id in accesses:
		var public_interior:=false
		for junction in world.data.junctions:
			if not junction.roads.any(func(raw):return int(raw)==id):continue
			for other in junction.roads:
				if int(other)!=id and not accesses.has(int(other)) and not ring_ids.has(int(other)) and (label!="ambient" or Network.ambient_allowed(world.data.roads[int(other)])):public_interior=true
		details[id]={"entry":0,"exit":0,"internal":0,"public_interior_required":public_interior}
	for e in net.edges:
		if bool(e.connector):continue
		for next in e.next:
			var target:Dictionary=net.edges[int(next)]
			if bool(target.connector) and target.next.size()==1:target=net.edges[int(target.next[0])]
			var from:=int(e.road);var to:=int(target.road)
			if details.has(from) and ring_ids.has(to):details[from].entry+=1
			if ring_ids.has(from) and details.has(to):details[to].exit+=1
			if details.has(from) and not details.has(to) and not ring_ids.has(to):details[from].internal+=1
			if details.has(to) and not details.has(from) and not ring_ids.has(from):details[to].internal+=1
	check("all_six_real_access_roads_join_ring_and_interior_"+label,details.size()>=6 and details.values().all(func(row):return int(row.entry)>0 and int(row.exit)>0 and (not bool(row.public_interior_required) or int(row.internal)>0)),details)
func drive_closed_loop(spec:Dictionary)->void:
	var path:PackedVector2Array=spec.path;var segments:Array[PackedVector2Array]=[]
	var current:=PackedVector2Array([path[0]]);var current_m:=0.0
	for i in range(1,path.size()):
		current_m+=path[i-1].distance_to(path[i]);current.append(path[i])
		if current_m>=1300 and i<path.size()-2:segments.append(current);current=PackedVector2Array([path[i]]);current_m=0.0
	if current.size()>1:segments.append(current)
	var visited:Dictionary={};var total:=0.0;var max_height:=0.0;var min_height:=0.0;var outside:=0;var contacts:=0;var completed:=true
	var vehicle_id:="acura-integra" if int(spec.dir)>0 else "ford-f150"
	for i in segments.size():
		var row:Dictionary=await physical_route("ring_%d_leg_%d"%[spec.dir,i+1],segments[i],vehicle_id,["ASPHALT","CONCRETE"],i==0,22.0)
		if row.is_empty():completed=false;break
		total+=float(row.actual_m);max_height=maxf(max_height,float(row.max_height));min_height=minf(min_height,float(row.min_height));outside+=int(row.outside_expected_surface);contacts+=int(row.contacts)
		for name in row.visited_roads:visited[name]=true
		if not bool(row.completed) or int(row.contacts)>0 or int(row.outside_expected_surface)>0:completed=false;break
	var missed:Array=[]
	for name in ring_names:
		if not visited.has(name):missed.append(name)
	var finish_error:=car.global_position.distance_to(path[0]*PPM)/PPM
	check("actual_full_loop_dir_%d_no_teleport"%spec.dir,completed and total>=float(spec.distance)*.9 and contacts==0 and outside==0 and missed.is_empty() and finish_error<20.0 and max_height>5.9 and min_height>=-.1 and car.road_layer==0,[total,spec.distance,segments.size(),finish_error,max_height,min_height,contacts,outside,missed])
func route_from_access()->void:
	var access_name:=Prefix+"Alder west access";var main_name:=Prefix+"West straight"
	var p:Vector2=planner.road_anchor(access_name,0,.65);var highway:=Vector2(45,1020)
	for reversed in [false,true]:
		var plan:Dictionary=planner.plan(highway if reversed else p,p if reversed else highway,Vector2.ZERO,main_name if reversed else access_name,access_name if reversed else main_name)
		var names:Array=[]
		for edge in plan.get("edges",[]):names.append(world.data.roads[int(graph.edges[int(edge)].road)].name)
		check("actual_navigation_uses_ring_access_"+str(reversed),not plan.is_empty() and names.has(main_name) and names.has(access_name) and names.all(func(name):return name in [main_name,access_name]) and float(plan.length_m)<500,[names,plan.get("length_m",0)])
		if not plan.is_empty() and float(plan.length_m)<500:
			var off:Array=[]
			for point in plan.points_m:
				if str(world.surface_at(point*PPM).name) not in ["ASPHALT","CONCRETE"]:off.append([point,str(world.surface_at(point*PPM).name)])
			check("actual_directed_access_lane_samples_on_pavement_"+str(reversed),off.is_empty(),[plan.points_m.size(),off])
			await physical_route("actual_ring_access_"+str(reversed),plan.points_m,"acura-integra" if not reversed else "ford-f150",["ASPHALT","CONCRETE"],true,4.5 if not reversed else 10.0,Callable(),func():return PreciseDriver.new() if not reversed else Driver.new())
func drive_causeway()->void:
	for direction in [1,-1]:
		var route:=full_path([[Prefix+"East approach",false,-90,99999],[Prefix+"North causeway ramp",false],[Prefix+"Crown Bay causeway",false],[Prefix+"South causeway ramp",false],[Prefix+"Southern expressway",false,0,90]])
		if direction<0:route.reverse()
		var row:=await physical_route("actual_grade_causeway_%d"%direction,route,"acura-integra" if direction>0 else "ford-f150",["ASPHALT","CONCRETE"],true,19.0)
		check("native_causeway_both_approaches_grade_%d"%direction,not row.is_empty() and bool(row.completed) and float(row.max_height)>5.9 and int(row.layer)==0 and float(row.max_height_step)<.3 and row.visited_roads.has(Prefix+"North causeway ramp") and row.visited_roads.has(Prefix+"Crown Bay causeway") and row.visited_roads.has(Prefix+"South causeway ramp"),row)
func ring_traffic(traffic:Node)->void:
	var at:=Vector2(1000,45);car.set_physics_process(false);Grid.teleport(car,Grid.pose(at,Vector2.RIGHT));world.stream_at(car.global_position);await frames(20)
	traffic.random.seed=881;traffic.enabled=true
	var first:Dictionary={};var moved:Dictionary={};var peak:=0;var valid:=true
	for tick in 2200:
		await physics_frame;peak=maxi(peak,traffic.agents.size())
		for agent in traffic.agents:
			var identity:=int(agent.uid);var node:Node2D=agent.node;var edge:=int(agent.edge)
			if not is_instance_valid(node) or edge<0 or edge>=traffic.network.edges.size():valid=false;continue
			if not ring_ids.has(int(traffic.network.edges[edge].road)):continue
			if not first.has(identity):first[identity]=node.global_position
			elif node.global_position.distance_to(first[identity])>PPM*25.0:moved[identity]=true
	check("actual_native_ambient_traffic_drives_ring_lanes",valid and peak>=3 and peak<=30 and moved.size()>=2,[peak,moved.size(),first.size()])
	traffic.enabled=false;traffic.clear_traffic();await frames(5)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("exact_crown_catalog_candidate",not candidate.is_empty()):finish();return
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("real_published_game_scene",world.initialization_complete and is_instance_valid(car)):finish();return
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,_velocity:Vector2):
		crashes+=1
		var ray:=PhysicsRayQueryParameters2D.create(point+normal*PPM*.15,point-normal*PPM*.8,car.collision_mask,[car.get_rid()])
		var hit:=world.get_world_2d().direct_space_state.intersect_ray(ray)
		last_contact={"point_m":point/PPM,"normal":normal,"speed_mps":speed,"car_layer":car.road_layer}
		if not hit.is_empty() and hit.collider is StaticBody2D:
			var body:StaticBody2D=hit.collider;var shape:Node=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
			last_contact["owner"]=str(shape.get_meta("editor_prop_key","")) if is_instance_valid(shape) else ""
			last_contact["shape"]=str(shape.shape.get_class()) if shape is CollisionShape2D else ""
			last_contact["body_layer"]=body.collision_layer)
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	ring_ids=ring_ids_for(Order)
	if not check("ten_mainline_sections_present",ring_ids.size()==Order.size(),ring_ids):finish();return
	for id in ring_ids:
		var r:Dictionary=world.data.roads[id];ring_names.append(str(r.name))
		check("actual_four_lane_22m_mainline_"+str(r.name),str(r.kind)=="highway" and int(r.lanes)==4 and absf(float(r.width)-22.0)<.01,[r.kind,r.lanes,r.width])
	var perimeter:=perimeter_length();check("genuine_perimeter_distance",perimeter>9500,perimeter)
	var cycles:=inspect_ring(graph,"navigation",perimeter)
	inspect_ring(traffic.network,"ambient",perimeter)
	inspect_access(graph,"navigation");inspect_access(traffic.network,"ambient")
	var args:=OS.get_cmdline_user_args()
	if not "--graph-only" in args:
		if "--causeway-only" in args:await drive_causeway()
		else:await route_from_access();await ring_traffic(traffic)
		if not "--access-only" in args and not "--causeway-only" in args:
			if "--full-loop" in args:
				for spec in cycles:await drive_closed_loop(spec)
			else:await drive_causeway()
	check("bounded_ring_streaming_no_failed_chunks",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.failed_chunks])
	check("immutable_catalog_and_play_selector_preserved",original.keys().all(func(path):return signature(path)==original[path]))
	game.queue_free();await frames(3);game=null
	print("CROWN HARBOR RING: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
