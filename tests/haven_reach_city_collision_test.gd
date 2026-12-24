extends SceneTree
## Requires a disposable isolated profile and the exact published Haven
## selection. Native streamed footprints and real PhysicsServer queries.
const Pub=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,d:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,d]);if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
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
	var bycell:Dictionary={}
	for prop in world.data.props:
		if str(prop.get("authoring_id","")).begins_with("prop-city-infill-") and prop.kind=="building":
			var v:=Vector2(float(prop.p[0]),float(prop.p[1]));var cell:=Vector2i((v/float(world.chunk_m)).floor())
			if not bycell.has(cell):bycell[cell]=[]
			bycell[cell].append(prop)
	var actual:=0;var min_ratio:=INF;var max_ratio:=0.0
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
	var props_added:int=0
	for cell in bycell:props_added+=bycell[cell].size()
	var authoring:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map-editor/maps/haven-reach.world.json"))
	var source_count:int=authoring.props.filter(func(p):return str(p.id).begins_with("prop-city-infill-")).size()
	check("all_new_buildings_are_real_native_fit_colliders",actual==props_added and props_added==source_count and source_count>=125,[actual,props_added,min_ratio,max_ratio,bycell.size()])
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
				if is_instance_valid(shape_node) and str(shape_node.get_meta("editor_prop_key","")).begins_with("authored:prop-city-infill-"):new_hit=true
		contact_points[str(marker.id)]=not new_hit
		if new_hit:check("new_building_blocks_marker_"+str(marker.id),false)
		if str(marker.type)=="garage" and markers.travel_entitled(marker,false):
			var pose:Dictionary=markers.travel_pose(str(marker.id),car)
			check("owned_garage_still_has_clear_travel_"+str(marker.id),not pose.is_empty(),pose)
			if not pose.is_empty():travel_count+=1
	check("no_new_building_blocks_interaction_locations",contact_points.size()==21 and contact_points.values().all(func(v):return v),contact_points.size())
	check("at_least_one_owned_garage_still_accessible",travel_count>0,travel_count)
	check("active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN CITY COLLISION: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(0 if failures==0 else 1)
