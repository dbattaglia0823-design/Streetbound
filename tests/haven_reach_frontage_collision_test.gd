extends SceneTree
## Requires a disposable isolated profile and the exact published Haven
## selection. Native streamed footprints and real PhysicsServer queries.
const Pub=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Geometry=preload("res://scripts/world/map_geometry.gd")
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
		if str(before.get("asset_path",""))!=str(after.get("asset_path","")) or before.size!=after.size or before.kind!=after.kind:asset_changed.append(id)
	check("baseline_building_ids_and_art_footprints_preserved",baseline_count>300 and missing.is_empty() and asset_changed.is_empty(),[baseline_count,current_buildings.size(),missing,asset_changed])
	var bycell:Dictionary={};var moved_ids:Dictionary={};var moved_count:=0;var added_count:=0
	for prop in world.data.props:
		var id:=str(prop.get("authoring_id",""))
		if str(prop.kind) not in ["building","house"]:continue
		var previous:Dictionary=old.get(id,{})
		if previous.is_empty() or previous.p!=prop.p or not is_equal_approx(float(previous.angle),float(prop.angle)) or previous.size!=prop.size:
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
	check("all_relocated_or_added_buildings_have_real_fitted_native_colliders",actual==props_added and moved_count>=343 and props_added==moved_count+added_count,[actual,moved_count,added_count,min_ratio,max_ratio,bycell.size()])
	check("relocated_native_solid_shapes_do_not_overlap_actual_paved_road_strips",road_overlap.is_empty() and lane_points_checked>0,[lane_points_checked,road_overlap])
	var paths:Dictionary={};var walk_cells:Dictionary={}
	for prop in world.data.props:
		if str(prop.kind)!="sidewalk":continue
		var id:=str(prop.get("authoring_id",""))
		var building_id:=""
		if id.begins_with("prop-city-walk-"):building_id=id.trim_prefix("prop-city-walk-")
		elif id.begins_with("prop-front-walk-"):building_id=id.trim_prefix("prop-front-walk-")
		if not moved_ids.has("authored:"+building_id):continue
		paths[building_id]=prop
		var midpoint:=Vector2(prop.p[0],prop.p[1]);var cell:=Vector2i((midpoint/float(world.chunk_m)).floor())
		if not walk_cells.has(cell):walk_cells[cell]=[]
		walk_cells[cell].append(prop)
	var live_walks:=0;var invalid_paths:Array=[];var walk_obstacles:Array=[];var walk_samples:=0
	for cell in walk_cells:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*20
		car.global_position=center;world.stream_at(center)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk) or not chunk.stream_active:check("walk_chunk_active_"+str(cell),false);continue
		var clip:Node=chunk.get_node_or_null("SidewalkClip")
		if not is_instance_valid(clip) or clip.get_child_count()==0:check("walk_render_node_"+str(cell),false);continue
		var scenery:Node=clip.get_child(0)
		var render_ids:Dictionary={}
		for prop in scenery.prop_list:render_ids[str(prop.authoring_id)]=true
		for prop in walk_cells[cell]:
			var pts:Array=prop.get("sidewalk_points",[])
			var valid:bool=not bool(prop.solid) and pts.size()>=2 and float(prop.get("sidewalk_width",0))>=1.5 and scenery.is_visible_in_tree() and render_ids.has(str(prop.authoring_id))
			if valid:
				var a:=Vector2(pts[0][0],pts[0][1]);var b:=Vector2(pts[-1][0],pts[-1][1])
				valid=a.distance_to(b)>.1
				var c:=Vector2(prop.p[0],prop.p[1])
				var axes:=Vector2(prop.get("sidewalk_scale",[1,1])[0],prop.get("sidewalk_scale",[1,1])[1])
				var aa:=c+(a*axes).rotated(float(prop.angle));var bb:=c+(b*axes).rotated(float(prop.angle))
				var tangent:Vector2=(bb-aa).normalized().orthogonal()
				for t in [.25,.5,.75]:
					for side in [-.42,0.0,.42]:
						var query:=PhysicsPointQueryParameters2D.new();query.position=(aa.lerp(bb,float(t))+tangent*float(side))*20.0;query.collision_mask=1;query.exclude=[car.get_rid()]
						var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32);walk_samples+=1
						for hit in hits:
							if hit.collider is StaticBody2D:
								var body:StaticBody2D=hit.collider
								var node:Object=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
								walk_obstacles.append([prop.authoring_id,str(node.get_meta("editor_prop_key","")) if is_instance_valid(node) else "unidentified",query.position/20.0])
			if valid:live_walks+=1
			else:invalid_paths.append(str(prop.authoring_id))
	check("every_relocated_building_has_native_visible_nonsolid_pedestrian_link",live_walks==moved_count+added_count and paths.size()==live_walks,[live_walks,paths.size(),invalid_paths])
	check("actual_pedestrian_link_interiors_free_of_solid_obstacles",walk_samples==live_walks*9 and walk_obstacles.is_empty(),[walk_samples,walk_obstacles.slice(0,20),walk_obstacles.size()])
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
				if is_instance_valid(shape_node) and moved_ids.has(str(shape_node.get_meta("editor_prop_key",""))):new_hit=true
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
