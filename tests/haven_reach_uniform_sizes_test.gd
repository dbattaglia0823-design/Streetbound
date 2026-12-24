extends "res://tests/haven_reach_attached_rows_test.gd"
## Independent physical sprite geometry audit; baseline expects historic
## heterogeneity, candidate expects one local fitted rect per exact sprite.
const BASELINE="res://worlds/published/world-ced8f632375d8c385318.world.json"
const BASELINE_SOURCE="res://worlds/published/source-ced8f632375d8c385318.world.json"
func building(prop:Dictionary)->bool:
	return Fit.is_building_kind(str(prop.kind)) and not str(prop.get("asset_path","")).is_empty()
func group_key(prop:Dictionary)->String:
	return str(prop.asset_path)+"|"+JSON.stringify(prop.get("asset_region",[]))
func vec2(raw:Array)->Vector2:return Vector2(float(raw[0]),float(raw[1]))
func is_house(path:String)->bool:
	return "/Houses/" in path or (path.get_file().begins_with("House") and not path.get_file().begins_with("Household"))
func footprint(prop:Dictionary,fit:bool)->PackedVector2Array:
	var size:=vec2(prop.size)
	var rect:=Rect2(-size*.5,size)
	if fit:
		var texture:=Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[]))
		rect=Fit.collision_rect(texture,size,str(prop.kind),str(prop.asset_path))
	var corners:=PackedVector2Array()
	for point in [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]:
		corners.append(vec2(prop.p)+Vector2(point).rotated(float(prop.angle)))
	return corners
func footprint_gap(a:PackedVector2Array,b:PackedVector2Array)->float:
	if not Geometry2D.intersect_polygons(a,b).is_empty():return 0.0
	var nearest:=INF
	for i in a.size():
		for j in b.size():
			nearest=minf(nearest,a[i].distance_to(Geometry2D.get_closest_point_to_segment(a[i],b[j],b[(j+1)%b.size()])))
			nearest=minf(nearest,b[j].distance_to(Geometry2D.get_closest_point_to_segment(b[j],a[i],a[(i+1)%a.size()])))
	return nearest

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile");quit(1);return
	var before_mode:bool="--baseline" in OS.get_cmdline_user_args()
	var size_only:=before_mode or "--size-only" in OS.get_cmdline_user_args()
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	if descriptor!=JSON.parse_string(FileAccess.get_file_as_string(Pub.MANIFEST)) or Pub.current().id!="haven-reach.world.json":
		printerr("FAIL exact published Haven required");quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	check("immutable_pre_normalization_archive_and_source",FileAccess.get_sha256(BASELINE)=="ced8f632375d8c3853183485ce23505dda415356c1878aec327c56c97054803e" and FileAccess.get_sha256(BASELINE_SOURCE)=="7f32eb61a56f08a3332bab5590ee81b6a2800e090c585a881e17722bfab2d7c1")
	var old_raw:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	var new_raw:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.current().archive))
	var old_src:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(BASELINE_SOURCE))
	var new_src:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.current().source))
	var raw_keys:=["bridges","walls","terrain","terrainHeight","editor_races","editor_markers","editor_game_markers","editor_dealerships","pois","spawn","size"]
	if size_only:raw_keys.append_array(["roads","segments","junctions","road_crossings","road_connections"])
	# The authorized pawn relocation changes exactly one asphalt approach
	# and one existing event marker. Derive a complete expected copy of the
	# immutable baseline, preserving every other terrain/event field and
	# array order. Size-only historical runs still require exact originals.
	var expected_raw:Dictionary=old_raw.duplicate(true)
	var expected_src:Dictionary=old_src.duplicate(true)
	if not size_only:
		var outline:Array=[[900.0,1013.0],[910.8,1020.0],[929.6,1020.0],[933.6,1016.0],[933.6,1000.0],[929.6,996.0],[910.8,996.0],[900.0,1003.0]]
		var src_region:Dictionary=expected_src.regions[63]
		var baked_region:Dictionary=expected_raw.terrain[64]
		var identities_ok:bool=src_region.id=="region-approach-robbery-pawn" and src_region.name=="Market Pawn Shop paved forecourt" and baked_region.editor_name==src_region.name and baked_region.kind=="asphalt"
		src_region.points=outline.map(func(p):return {"x":p[0],"y":p[1]})
		baked_region.points=outline
		for marker in [expected_src.markers[27],expected_raw.editor_markers[27],expected_raw.editor_game_markers[27]]:
			identities_ok=identities_ok and marker.id=="marker-robbery-pawn" and marker.name=="Market Pawn Shop" and marker.type=="robbery_target"
			marker.x=921.6;marker.y=1008.0
		var poi:Dictionary=expected_raw.pois[26]
		identities_ok=identities_ok and poi.name=="Market Pawn Shop" and poi.category=="ROBBERY_TARGET"
		poi.position=[921.6,1008.0]
		check("only_authorized_market_pawn_terrain_marker_and_poi_relocation",identities_ok and new_src.regions[63]==src_region and new_src.markers[27]==expected_src.markers[27] and new_raw.terrain[64]==baked_region and new_raw.editor_markers[27]==expected_raw.editor_markers[27] and new_raw.editor_game_markers[27]==expected_raw.editor_game_markers[27] and new_raw.pois[26]==poi)
	var raw_delta:Array=[]
	for key in raw_keys:
		if expected_raw.get(key)!=new_raw.get(key):raw_delta.append(key)
	check("baked_protected_terrain_and_event_geometry_exact_except_authorized_pawn",raw_delta.is_empty(),raw_delta)
	var src_delta:Array=[]
	for key in ["world","regions","races","markers","dealerships","terrainHeight"]:
		if expected_src.get(key)!=new_src.get(key):src_delta.append(key)
	check("authored_terrain_and_gameplay_entities_exact_except_authorized_pawn",src_delta.is_empty(),src_delta)
	if size_only:
		check("size_only_all_authored_roads_unchanged",old_src.roads==new_src.roads)
	else:
		check("all_69_original_authored_roads_and_three_surface_access_roads",old_src.roads.size()==69 and new_src.roads.size()==72 and new_src.roads.slice(0,69)==old_src.roads and str(new_src.roads[69].name)=="Blackline Workshop Access" and str(new_src.roads[70].name)=="Blackline Surface Cross Street" and str(new_src.roads[71].name)=="Marina Hotel Driveway",[old_src.roads.size(),new_src.roads.size()])
		var changed_geometry:Array=[]
		for i in old_raw.roads.size():
			var before:Dictionary=old_raw.roads[i];var after:Dictionary=new_raw.roads[i]
			for key in ["id","name","anchors","surface","width","lanes","kind","elevation","traffic_enabled","editor_draw_order","sidewalk_width_m"]:
				if before.get(key)!=after.get(key):changed_geometry.append([i,key])
		check("original_baked_road_identity_anchor_surface_and_layer_unchanged",changed_geometry.is_empty(),changed_geometry)
		var connections:Dictionary={}
		for pair in new_raw.road_connections:connections[JSON.stringify(pair)]=true
		check("all_original_road_connections_preserved",old_raw.road_connections.all(func(pair):return connections.has(JSON.stringify(pair))))
		check("new_access_roads_both_ground_level",not new_raw.roads[69].has("elevation") and not new_raw.roads[70].has("elevation") and not new_raw.roads[71].has("elevation"))
	var old_props:Dictionary={}
	var new_props:Dictionary={}
	for p in old_raw.props:
		if building(p):old_props[str(p.authoring_id)]=p
	for p in new_raw.props:
		if building(p):new_props[str(p.authoring_id)]=p
	check("all_796_original_building_ids_and_art_preserved",old_props.size()==796 and new_props.size()==old_props.size() and old_props.keys().all(func(id):return new_props.has(id) and group_key(new_props[id])==group_key(old_props[id]) and new_props[id].kind==old_props[id].kind and new_props[id].solid==old_props[id].solid),[old_props.size(),new_props.size()])
	var raw_groups:Dictionary={}
	for prop in new_props.values():
		var key:=group_key(prop)
		if not raw_groups.has(key):raw_groups[key]={}
		raw_groups[key][JSON.stringify(prop.size,"",true,true)]=true
	var raw_varied:int=raw_groups.values().filter(func(g):return g.size()>1).size()
	check("exact_baked_dimension_tuple_per_sprite",raw_groups.size()==48 and (raw_varied==27 if before_mode else raw_varied==0),[raw_groups.size(),raw_varied])
	var old_protected:Dictionary={};var new_protected:Dictionary={}
	for p in old_raw.props:
		if p.kind in ["lot","forecourt","decorative_vehicle","parked_car"] or str(p.get("asset_path","")).begins_with("Vehicles/"):old_protected[str(p.authoring_id)]=p
	for p in new_raw.props:
		if p.kind in ["lot","forecourt","decorative_vehicle","parked_car"] or str(p.get("asset_path","")).begins_with("Vehicles/"):new_protected[str(p.authoring_id)]=p
	check("all_original_parking_and_vehicle_art_properties_unchanged",old_protected.keys().all(func(id):return new_protected.has(id) and old_protected[id]==new_protected[id]) and (old_protected==new_protected if size_only else new_protected.size()>old_protected.size()),[old_protected.size(),new_protected.size()])
	if not size_only:
		var old_containers:Dictionary={};var new_containers:Dictionary={}
		for p in old_raw.props:
			if "Shipping Containers/" in str(p.get("asset_path","")):old_containers[str(p.authoring_id)]=p
		for p in new_raw.props:
			if "Shipping Containers/" in str(p.get("asset_path","")):new_containers[str(p.authoring_id)]=p
		var removed:Array=old_containers.keys().filter(func(id):return not new_containers.has(id))
		check("only_46_blackline_decorative_containers_removed",removed.size()==46 and removed.all(func(id):return str(old_containers[id].editor_name)=="Blackline container yard") and new_containers.keys().all(func(id):return old_containers.has(id) and new_containers[id]==old_containers[id]),[removed.size(),new_containers.size()])
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle
	car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	# Require every named commercial/industrial site to have a real
	# adjacent shared/customer parking parcel, using actual fitted hulls.
	if not size_only:
		var sites:Dictionary={}
		var lots_by_id:Dictionary={}
		for prop in world.data.props:
			var id:=str(prop.get("authoring_id",""))
			if building(prop):sites[id]=prop
			if str(prop.kind)=="lot" and not "driveway parking" in str(prop.get("editor_name","")).to_lower():lots_by_id[id]=prop
		var site_ids:Array=[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,20,21,22,23,24,25,26,27,2756,2757,2758,2759]
		var shared_ids:Array=[2,9,21,2757,2758]
		var missing_sites:Array=[];var gaps:Dictionary={}
		for number in site_ids:
			var id: String="prop-hr-%04d"%int(number)
			var lot_id: String="prop-shop-parking-%04d"%int(number)
			if not sites.has(id):missing_sites.append(id);continue
			var box:=footprint(sites[id],true)
			var nearest:=INF
			if int(number) in shared_ids:
				for lot in lots_by_id.values():nearest=minf(nearest,footprint_gap(box,footprint(lot,false)))
			elif lots_by_id.has(lot_id):nearest=footprint_gap(box,footprint(lots_by_id[lot_id],false))
			if nearest<.9 or nearest>(12.05 if int(number) in shared_ids else 15.05):missing_sites.append([id,nearest])
			gaps[id]=nearest
		check("all_29_commercial_sites_have_actual_adjacent_parking",missing_sites.is_empty() and gaps.size()==29,[missing_sites,gaps])
	var bycell:Dictionary={}
	for prop in world.data.props:
		if not building(prop):continue
		var cell:=Vector2i((vec2(prop.p)/float(world.chunk_m)).floor())
		if not bycell.has(cell):bycell[cell]=[]
		bycell[cell].append(prop)
	var groups:Dictionary={};var registered:=0;var bad:Array=[]
	for cell in bycell:
		var at:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*20
		car.global_position=at;world.stream_at(at)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk) or not is_instance_valid(chunk.collider_body) or not chunk.stream_active:
			bad.append(["chunk",cell]);continue
		var body:StaticBody2D=chunk.collider_body
		var shapes:Dictionary={}
		for node in body.get_children():
			if node is CollisionShape2D:shapes[str(node.get_meta("editor_prop_key",""))]=node
		var render_ids:Dictionary={};render_assignment(chunk,render_ids)
		for prop in bycell[cell]:
			var id: String="authored:"+str(prop.authoring_id)
			var found:CollisionShape2D=shapes.get(id)
			if found==null or found.disabled or not found.shape is RectangleShape2D:
				bad.append(["missing",id]);continue
			var nominal:=vec2(prop.size)
			var texture:Texture2D=Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[]))
			if texture==null:bad.append(["texture",id]);continue
			var expected:Rect2=Fit.collision_rect(texture,nominal*20,str(prop.kind),str(prop.asset_path))
			var actual_size:Vector2=found.shape.size/20
			var actual_offset:Vector2=(found.global_position/20-vec2(prop.p)).rotated(-float(prop.angle))
			var query:=PhysicsPointQueryParameters2D.new();query.position=found.global_position;query.collision_mask=1;query.exclude=[car.get_rid()]
			var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32)
			var physical:=hits.any(func(hit):return hit.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))==found)
			if not physical or actual_size.distance_to(expected.size/20)>.003 or actual_offset.distance_to(expected.get_center()/20)>.003 or not render_ids.has(id):
				bad.append([id,physical,actual_size,actual_offset,expected,render_ids.has(id)]);continue
			registered+=1
			var key:=group_key(prop)
			if not groups.has(key):groups[key]={"count":0,"nominal":{},"shape":{},"area":{}}
			groups[key].count+=1
			groups[key].nominal[str(nominal)]=true
			groups[key].shape[str(actual_size)]=true
			groups[key].area[actual_size.x*actual_size.y]=true
	check("all_796_buildings_rendered_and_physically_registered_expected_fitted_rect",registered==796 and bad.is_empty(),[registered,bad.slice(0,10),bad.size(),bycell.size()])
	var varied:Array=[];var house_areas:Array[float]=[];var tower_areas:Array[float]=[];var attached_areas:Array[float]=[];var warehouse_areas:Array[float]=[]
	for key in groups:
		var g:Dictionary=groups[key]
		print("BUILDING GROUP ",key," ",g.count," nominal=",g.nominal.keys()," fitted=",g.shape.keys())
		if g.nominal.size()!=1 or g.shape.size()!=1:varied.append(key)
		for area in g.area.keys():
			if is_house(str(key)):house_areas.append(float(area))
			if "Skyscraper" in key:tower_areas.append(float(area))
			if "ConnectedBuilding" in key:attached_areas.append(float(area))
			if "Warehouse.png" in key:warehouse_areas.append(float(area))
	check("all_48_sprite_size_groups_meet_expected_uniformity",groups.size()==48 and (varied.size()==27 if before_mode else varied.is_empty()),[groups.size(),varied.size(),varied])
	house_areas.sort();tower_areas.sort();attached_areas.sort();warehouse_areas.sort()
	print("FITTED AREA RANGES ",{"house":house_areas,"tower":tower_areas,"attached":attached_areas,"warehouse":warehouse_areas})
	if not before_mode:
		check("towers_meaningfully_larger_than_typical_house",float(tower_areas.min())>1.15*house_areas[house_areas.size()/2], [tower_areas,house_areas])
		check("attached_storefronts_small_and_warehouses_larger",float(attached_areas.max())<house_areas[house_areas.size()/2] and float(warehouse_areas.min())>house_areas[house_areas.size()/2])
	if not size_only:
		var links:Array=world.data.props.filter(func(p):return str(p.get("authoring_id","")).begins_with("prop-shop-walk-"))
		var blocked:Array=[];var samples:=0;var rendered_links:Dictionary={}
		for link in links:
			var id:String="authored:"+str(link.authoring_id)
			if str(link.kind)!="sidewalk" or link.solid:
				blocked.append([id,"not a non-solid sidewalk"]);continue
			var axes:=vec2(link.get("sidewalk_scale",[1.0,1.0]))
			var points:=PackedVector2Array()
			for p in link.sidewalk_points:points.append(vec2(link.p)+(vec2(p)*axes).rotated(float(link.angle)))
			for i in range(1,points.size()):
				var a:=points[i-1];var b:=points[i];var midpoint:Vector2=(a+b)*.5
				car.global_position=midpoint*PPM;world.stream_at(car.global_position)
				var cell:=Vector2i((midpoint/float(world.chunk_m)).floor())
				if not world.chunks.has(cell):world._build_chunk(cell)
				await frames(4)
				var chunk:Node=world.chunks.get(cell)
				var render_ids:Dictionary={}
				if is_instance_valid(chunk):render_assignment(chunk,render_ids)
				if not render_ids.has(id):blocked.append([id,"native art not rendered",cell])
				else:rendered_links[id]=true
				var tangent:Vector2=(b-a).normalized().orthogonal()
				for t in [.2,.5,.8]:
					for lateral in [-.3,0.0,.3]:
						var point:Vector2=a.lerp(b,float(t))+tangent*float(lateral)
						var query:=PhysicsPointQueryParameters2D.new()
						query.position=point*PPM;query.collision_mask=1;query.exclude=[car.get_rid()]
						var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32)
						samples+=1
						if hits.any(func(hit):return hit.collider is StaticBody2D):blocked.append([id,"pedestrian interior collision",point])
						var road:=Geometry.nearest_road(world,point*PPM,12.0,func(r:Dictionary,_q:Vector2)->bool:return not r.has("elevation"))
						if not road.is_empty() and float(road.get("distance_to_road_edge_m",INF))<-.05:blocked.append([id,"crosses driving lane",point,road.road_id])
		check("all_29_new_shop_parking_walks_rendered_and_clear",links.size()==29 and rendered_links.size()==29 and blocked.is_empty() and samples>=261,[links.size(),rendered_links.size(),samples,blocked.slice(0,12),blocked.size()])
	check("qa_active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN UNIFORM SIZE QA: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(0 if failures==0 else 1)
