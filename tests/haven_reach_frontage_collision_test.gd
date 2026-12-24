extends SceneTree
## Requires a disposable isolated profile and the exact published Haven
## selection. Native streamed footprints and real PhysicsServer queries.
const Pub=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Geometry=preload("res://scripts/world/map_geometry.gd")
const Walkways=preload("res://scripts/world/urban_walkways.gd")
const BASELINE="res://worlds/published/world-14ec96f2e72cd710052c.world.json"
const BASELINE_SHA="14ec96f2e72cd710052c2ec402ffa63561a3f622fdfe35c9ac0c21ec680738a0"
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,d:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,d]);if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func check_baseline()->bool:
	return FileAccess.file_exists(BASELINE) and FileAccess.get_sha256(BASELINE)==BASELINE_SHA
func shape_polygon(shape:CollisionShape2D)->PackedVector2Array:
	var half:Vector2=shape.shape.size*.5
	var corners:=PackedVector2Array()
	for point in [Vector2(-half.x,-half.y),Vector2(half.x,-half.y),Vector2(half.x,half.y),Vector2(-half.x,half.y)]:
		corners.append((shape.global_position+Vector2(point).rotated(shape.global_rotation))/20.0)
	return corners
func poly_area(points:PackedVector2Array)->float:
	var area:=0.0
	for i in points.size():area+=(points[i]-points[0]).cross(points[(i+1)%points.size()]-points[0])
	return absf(area)*.5
func walk_points(prop:Dictionary)->PackedVector2Array:
	var points:=PackedVector2Array()
	var c:=Vector2(prop.p[0],prop.p[1]);var raw_axes:Array=prop.get("sidewalk_scale",[1,1]);var axes:=Vector2(raw_axes[0],raw_axes[1])
	for raw in prop.get("sidewalk_points",[]):points.append(c+(Vector2(raw[0],raw[1])*axes).rotated(float(prop.angle)))
	return points
func shared_strip_margin(prop:Dictionary,point:Vector2)->float:
	var axes:Array=prop.get("sidewalk_scale",[1,1])
	# Shared strips are original metre-width unscaled sidewalk geometry.
	if not is_equal_approx(float(axes[0]),1.0) or not is_equal_approx(float(axes[1]),1.0):return -INF
	var pts:=walk_points(prop);var radius:=float(prop.get("sidewalk_width",0))*Walkways.PATH_WIDTH_SCALE*.5
	var gap:=INF
	for i in range(1,pts.size()):gap=minf(gap,Geometry2D.get_closest_point_to_segment(point,pts[i-1],pts[i]).distance_to(point))
	return radius-gap
func shared_strip_contains(prop:Dictionary,point:Vector2)->bool:
	return shared_strip_margin(prop,point)>=.015
func direct_door_path(world:Node,building:Dictionary)->PackedVector2Array:
	var outward:=Vector2.DOWN.rotated(float(building.angle))
	var door:=Vector2(building.p[0],building.p[1])+outward*float(building.size[1])*.5
	var road:Dictionary=Geometry.nearest_road(world,door*20.0,45.0,
		func(r:Dictionary,closest:Vector2)->bool:
			return str(r.kind) in ["local","arterial"] and not r.has("elevation") and str(r.surface)=="ASPHALT" and Walkways.width_px(r)>0 and outward.dot((closest-door).normalized())>.97)
	if road.is_empty():return PackedVector2Array()
	var real_road:Dictionary=world.data.roads[int(road.road_id)]
	var width:=Walkways.width_px(real_road)/20.0
	var centerline:Vector2=Vector2(road.closest_point_px)/20.0
	# Connect the authored +Y door to the center of the actual public
	# sidewalk. No arbitrary off-road endpoint or inferred property ID.
	var sidewalk:=centerline-outward*(float(real_road.width)*.5+width*.5)
	if door.distance_to(sidewalk)>.8*width+3.0 or door.distance_to(sidewalk)<.1:return PackedVector2Array()
	return PackedVector2Array([door,sidewalk])
func visible_walk_in_cell(world:Node,cell:Vector2i,id:String)->bool:
	var chunk:Node=world.chunks.get(cell)
	if not is_instance_valid(chunk) or not chunk.stream_active:return false
	var clip:Node=chunk.get_node_or_null("SidewalkClip")
	if not is_instance_valid(clip) or clip.get_child_count()==0:return false
	var scenery:Node=clip.get_child(0)
	return scenery.is_visible_in_tree() and scenery.prop_list.any(func(p):return str(p.authoring_id)==id)
# Door connections are an authored urban frontage contract, not every
# standalone service building whose dimensions were normalized.
func urban_frontage(prop:Dictionary)->bool:
	var name:=str(prop.get("editor_name",""))
	if str(prop.kind)=="building":
		for prefix in ["Market District ","Market infill ","Market courtyard ","Neighborhood mixed-use ","Eastgate "]:
			if name.begins_with(prefix):return true
	if str(prop.kind)=="house":
		for prefix in ["Old Haven","Bayview","Harbor Hill","West Shore"]:
			if name.begins_with(prefix):return true
	return false

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var active:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.MANIFEST))
	if descriptor!=active or Pub.current().id!="haven-reach.world.json":
		printerr("FAIL exact published Haven selection required in disposable checkout");quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle
	car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	if not check_baseline():quit(1);return
	var old:Dictionary={}
	var baseline:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	for prop in baseline.props:old[str(prop.get("authoring_id",""))]=prop
	var current_buildings:Dictionary={}
	for prop in world.data.props:
		if str(prop.kind) in ["building","house"]:current_buildings[str(prop.get("authoring_id",""))]=prop
	var missing:Array=[];var asset_changed:Array=[];var baseline_count:=0
	for id in old:
		var before:Dictionary=old[id]
		if str(before.kind) not in ["building","house"]:continue
		baseline_count+=1
		if not current_buildings.has(id):missing.append(id);continue
		var after:Dictionary=current_buildings[id]
		if str(before.get("asset_path",""))!=str(after.get("asset_path","")) or before.kind!=after.kind:asset_changed.append(id)
	check("baseline_building_ids_and_art_identity_preserved",baseline_count>300 and missing.is_empty() and asset_changed.is_empty(),[baseline_count,current_buildings.size(),missing,asset_changed])
	var bycell:Dictionary={};var moved_ids:Dictionary={};var moved_count:=0;var added_count:=0
	for prop in world.data.props:
		var id:=str(prop.get("authoring_id",""))
		if not urban_frontage(prop):continue
		var previous:Dictionary=old.get(id,{})
		moved_ids["authored:"+id]=true
		if previous.is_empty():added_count+=1
		else:moved_count+=1
		var v:=Vector2(float(prop.p[0]),float(prop.p[1]));var cell:=Vector2i((v/float(world.chunk_m)).floor())
		if not bycell.has(cell):bycell[cell]=[]
		bycell[cell].append(prop)
	var actual:=0;var min_ratio:=INF;var max_ratio:=0.0;var road_overlap:Array=[];var lane_points_checked:=0
	for cell in bycell:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*20
		car.global_position=center;world.stream_at(center)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk) or not is_instance_valid(chunk.collider_body):check("chunk_collider_"+str(cell),false);continue
		var body:StaticBody2D=chunk.collider_body
		for prop in bycell[cell]:
			var wanted:="authored:"+str(prop.authoring_id)
			var found:CollisionShape2D=null
			for child in body.get_children():
				if child is CollisionShape2D and child.get_meta("editor_prop_key","")==wanted:found=child;break
			if found==null or found.disabled or not found.shape is RectangleShape2D:
				check("missing_fitted_collision_"+wanted,false);continue
			var box:=found.shape as RectangleShape2D
			var nominal:=Vector2(prop.size[0],prop.size[1])*20
			var ratio:=box.size.x*box.size.y/(nominal.x*nominal.y)
			min_ratio=minf(min_ratio,ratio);max_ratio=maxf(max_ratio,ratio)
			var query:=PhysicsPointQueryParameters2D.new();query.position=found.global_position;query.collision_mask=1
			var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,16)
			var physically_registered:bool=hits.any(func(row):return row.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(row.shape)))==found)
			if not physically_registered or box.size.x<=0 or box.size.y<=0 or box.size.x>nominal.x+.01 or box.size.y>nominal.y+.01:check("invalid_fitted_collision_"+wanted,false,[box.size,nominal,physically_registered]);continue
			actual+=1
			var p_m:=Vector2(prop.p[0],prop.p[1])
			var shape_hull:=shape_polygon(found)
			var segments:Dictionary={}
			var radius:=Vector2(prop.size[0],prop.size[1]).length()*.5+25.0
			var cell_size:float=world.data.surface_cell
			var low:=Vector2i(((p_m-Vector2.ONE*radius)/cell_size).floor());var high:=Vector2i(((p_m+Vector2.ONE*radius)/cell_size).floor())
			for x in range(low.x,high.x+1):
				for y in range(low.y,high.y+1):
					for seg in world.data.surface_index.get("%d,%d"%[x,y],[]):segments[int(seg)]=true
			for seg in segments:
				var segment:Dictionary=world.data.segments[seg];var road:Dictionary=world.data.roads[int(segment.road)]
				if int(segment.get("layer",0))!=0 or road.has("elevation") or str(road.surface)!="ASPHALT" or str(road.kind)=="railway":continue
				var a:=Vector2(segment.a[0],segment.a[1]);var b:=Vector2(segment.b[0],segment.b[1])
				if Geometry2D.get_closest_point_to_segment(p_m,a,b).distance_to(p_m)>radius:continue
				var axis:Vector2=(b-a).normalized()
				if axis.length_squared()<.5:continue
				var normal:Vector2=axis.orthogonal();var half:=float(road.width)*.5
				var strip:=PackedVector2Array([a-normal*half,b-normal*half,b+normal*half,a+normal*half])
				for intersection in Geometry2D.intersect_polygons(shape_hull,strip):
					var overlap:=poly_area(intersection)
					if overlap>.01:road_overlap.append([wanted,road.id,overlap])
				lane_points_checked+=1
	var props_added:int=0
	for cell in bycell:props_added+=bycell[cell].size()
	check("all_relocated_or_added_buildings_have_real_fitted_native_colliders",actual==702 and props_added==702 and props_added==moved_count+added_count,[actual,moved_count,added_count,min_ratio,max_ratio,bycell.size()])
	check("relocated_native_solid_shapes_do_not_overlap_actual_paved_road_strips",road_overlap.is_empty() and lane_points_checked>0,[lane_points_checked,road_overlap])
	var paths:Dictionary={};var walk_cells:Dictionary={};var shared:Array[Dictionary]=[]
	for prop in world.data.props:
		if str(prop.kind)!="sidewalk":continue
		var id:=str(prop.get("authoring_id",""))
		if id.begins_with("prop-city-walk-shared-row-"):
			shared.append(prop);continue
		var building_id:=""
		if id.begins_with("prop-city-walk-"):building_id=id.trim_prefix("prop-city-walk-")
		elif id.begins_with("prop-front-walk-"):building_id=id.trim_prefix("prop-front-walk-")
		if not moved_ids.has("authored:"+building_id):continue
		var pts:=walk_points(prop)
		if pts.size()<2:continue
		paths[building_id]={"prop":prop,"a":pts[0],"b":pts[-1],"shared":false}
	var shared_members:=0;var used_shared:Dictionary={};var missing_doors:Array=[];var min_endpoint_margin:=INF;var min_near_door_margin:=INF
	for key in moved_ids:
		var id:String=str(key).trim_prefix("authored:")
		if paths.has(id):continue
		# The normalized continuous rows may reuse a shared frontage ribbon
		# for any unit. Independently prove the actual complete door route.
		var direct:=direct_door_path(world,current_buildings[id])
		if direct.size()!=2:
			missing_doors.append(id);continue
		var a:Vector2=direct[0];var b:Vector2=direct[1];var tangent:Vector2=(b-a).normalized().orthogonal()
		var selected:Dictionary={}
		var selected_endpoint_margin:=INF;var selected_near_margin:=INF
		for strip in shared:
			if bool(strip.solid) or float(strip.get("sidewalk_width",0))<1.5:continue
			var covered:=true
			# Centerline is continuous all the way to the door and public walk;
			# rounded caps need real width immediately inside, not a square
			# shoulder extending laterally past the facade at the exact tip.
			var direction:Vector2=(b-a).normalized()
			var endpoint_margin:=minf(shared_strip_margin(strip,a),shared_strip_margin(strip,b))
			var near_margin:=INF
			for t in [0.0,.125,.25,.375,.5,.625,.75,.875,1.0]:
				covered=covered and shared_strip_contains(strip,a.lerp(b,float(t)))
			for t in [.25,.5,.75]:
				for side in [-.42,.42]:
					covered=covered and shared_strip_contains(strip,a.lerp(b,float(t))+tangent*float(side))
			for near in [a+direction*.1,b-direction*.1]:
				for side in [-.3,.3]:
					var margin:=shared_strip_margin(strip,Vector2(near)+tangent*float(side))
					near_margin=minf(near_margin,margin)
					covered=covered and margin>=.015
			if covered:
				selected=strip;selected_endpoint_margin=endpoint_margin;selected_near_margin=near_margin;break
		if selected.is_empty():
			missing_doors.append(id);continue
		paths[id]={"prop":selected,"a":a,"b":b,"shared":true}
		shared_members+=1;used_shared[str(selected.authoring_id)]=true
		min_endpoint_margin=minf(min_endpoint_margin,selected_endpoint_margin);min_near_door_margin=minf(min_near_door_margin,selected_near_margin)
	check("all_shared_frontage_paths_are_used_by_actual_door_connections",missing_doors.is_empty() and used_shared.size()==shared.size(),
		{"shared_strips":shared.size(),"used":used_shared.size(),"members":shared_members,"minimum_endpoint_margin_m":min_endpoint_margin if shared_members>0 else null,"minimum_near_door_width_margin_m":min_near_door_margin if shared_members>0 else null,"missing_doors":missing_doors})
	for id in paths:
		var data:Dictionary=paths[id]
		var midpoint:Vector2=(Vector2(data.a)+Vector2(data.b))*.5;var cell:=Vector2i((midpoint/float(world.chunk_m)).floor())
		if not walk_cells.has(cell):walk_cells[cell]=[]
		walk_cells[cell].append({"building_id":id,"data":data})
	var live_walks:=0;var invalid_paths:Array=[];var walk_obstacles:Array=[];var walk_samples:=0
	for cell in walk_cells:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*20
		car.global_position=center;world.stream_at(center)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk) or not chunk.stream_active:check("walk_chunk_active_"+str(cell),false);continue
		for case in walk_cells[cell]:
			var data:Dictionary=case.data;var prop:Dictionary=data.prop;var id:=str(prop.authoring_id)
			var aa:Vector2=data.a;var bb:Vector2=data.b
			var valid:bool=not bool(prop.solid) and aa.distance_to(bb)>.1 and float(prop.get("sidewalk_width",0))>=1.5
			# A long shared strip may straddle a streamed-cell boundary. Every
			# cell containing the direct door connection must actually render
			# that same native path rather than merely contain a baked index.
			for p in [aa.lerp(bb,.05),aa.lerp(bb,.5),aa.lerp(bb,.95)]:
				var at:=Vector2i((Vector2(p)/float(world.chunk_m)).floor())
				if not world.chunks.has(at):world._build_chunk(at);await frames(2)
				valid=valid and visible_walk_in_cell(world,at,id)
			if valid:
				var tangent:Vector2=(bb-aa).normalized().orthogonal()
				for t in [.25,.5,.75]:
					for side in [-.42,0.0,.42]:
						var query:=PhysicsPointQueryParameters2D.new();query.position=(aa.lerp(bb,float(t))+tangent*float(side))*20.0;query.collision_mask=1;query.exclude=[car.get_rid()]
						var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32);walk_samples+=1
						for hit in hits:
							if hit.collider is StaticBody2D:
								var body:StaticBody2D=hit.collider
								var node:Object=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
								walk_obstacles.append([case.building_id,id,str(node.get_meta("editor_prop_key","")) if is_instance_valid(node) else "unidentified",query.position/20.0])
				live_walks+=1
			else:invalid_paths.append([case.building_id,id])
	check("every_relocated_building_has_native_visible_nonsolid_pedestrian_link",live_walks==702 and paths.size()==live_walks,
		{"door_connections":live_walks,"expected":moved_count+added_count,"shared_members":shared_members,"invalid":invalid_paths})
	check("actual_pedestrian_link_interiors_free_of_solid_obstacles",walk_samples==live_walks*9 and walk_obstacles.is_empty(),[walk_samples,walk_obstacles.slice(0,20),walk_obstacles.size()])
	var normalization_baseline:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-ced8f632375d8c385318.world.json"))
	var original_buildings:Dictionary={}
	for prop in normalization_baseline.props:
		if str(prop.kind) in ["building","house","warehouse","garage","fuel"]:original_buildings[str(prop.authoring_id)]=prop
	var changed_buildings:=moved_ids.duplicate()
	for prop in world.data.props:
		var previous:Dictionary=original_buildings.get(str(prop.get("authoring_id","")),{})
		if previous.is_empty():continue
		if prop.size!=previous.size or prop.p!=previous.p or prop.angle!=previous.angle:changed_buildings["authored:"+str(prop.authoring_id)]=true
	var markers:Node=game.authored_map_markers;var travel_count:=0
	var contact_points:Dictionary={}
	for marker in markers.markers:
		if str(marker.type) not in ["garage","contract_contact","robbery_target","contract_dropoff","dealership","fuel"]:continue
		var pos:=Vector2(float(marker.x),float(marker.y))*20
		car.global_position=pos;world.stream_at(pos);await frames(5)
		var query:=PhysicsPointQueryParameters2D.new();query.position=pos;query.collision_mask=1;query.exclude=[car.get_rid()]
		var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32)
		var new_hit:=false
		for hit in hits:
			if hit.collider is StaticBody2D:
				var shape_owner:int=hit.collider.shape_find_owner(int(hit.shape));var shape_node:Node=hit.collider.shape_owner_get_owner(shape_owner)
				if is_instance_valid(shape_node) and changed_buildings.has(str(shape_node.get_meta("editor_prop_key",""))):new_hit=true
		contact_points[str(marker.id)]=not new_hit
		if new_hit:check("new_building_blocks_marker_"+str(marker.id),false)
		if str(marker.type)=="garage" and markers.travel_entitled(marker,false):
			var pose:Dictionary=markers.travel_pose(str(marker.id),car)
			check("owned_garage_still_has_clear_travel_"+str(marker.id),not pose.is_empty(),pose)
			if not pose.is_empty():travel_count+=1
	check("no_new_building_blocks_interaction_locations",contact_points.size()==21 and contact_points.values().all(func(v):return v),contact_points.size())
	check("at_least_one_owned_garage_still_accessible",travel_count>0,travel_count)
	check("active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN FRONTAGE COLLISION: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(0 if failures==0 else 1)
