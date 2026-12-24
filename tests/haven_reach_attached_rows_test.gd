extends SceneTree
## Independent native articulated art/collision seam + actual compact-car
## contact regression. Must run on exact published Haven in isolated profile.
const Pub=preload("res://scripts/world/world_publication.gd")
const Art=preload("res://scripts/world/coast_art.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const GarageGeometry=preload("res://scripts/world/garage_geometry.gd")
const Geometry=preload("res://scripts/world/map_geometry.gd")
const PPM:=20.0
const PRIOR_SOURCE="res://worlds/published/source-285660d1210811a058f9.world.json"
const PRIOR_SOURCE_SHA="7cd14c6ba1244c5505a8c09c284330fbe7367d85e2ef400b641205c50b538111"
# Exact strong visible alpha .65 measured on the original imported 1254x1254
# art using its real native display transform. Collider fit is independently
# read from each actual streamed PhysicsServer shape, not these constants.
const VISIBLE:Dictionary={
	"ConnectedBuilding1":[-.20095694,.20095694,-.494417876,.493620425],
	"ConnectedBuilding2":[-.196969688,.196969718,-.494417876,.492822975],
	"ConnectedBuilding3":[-.198564589,.19936204,-.496810198,.495215297],
	"ConnectedBuilding4":[-.21451357,.215310991,-.494417876,.494417876],
	"ConnectedBuilding5":[-.209728867,.209728867,-.496810198,.496012747]}
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail]);if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func strong_visible_bounds(texture:Texture2D)->Array:
	var image:Image=texture.get_image()
	if image==null or image.is_empty():return []
	if image.is_compressed() and image.decompress()!=OK:return []
	image.convert(Image.FORMAT_RGBA8)
	var w:=image.get_width();var h:=image.get_height();var bytes:=image.get_data()
	var low:=Vector2i(w,h);var high:=Vector2i(-1,-1)
	for y in h:
		for x in w:
			if bytes[(y*w+x)*4+3]<166:continue
			low.x=mini(low.x,x);low.y=mini(low.y,y);high.x=maxi(high.x,x);high.y=maxi(high.y,y)
	if high.x<low.x or high.y<low.y:return []
	return [float(low.x)/w-.5,float(high.x+1)/w-.5,float(low.y)/h-.5,float(high.y+1)/h-.5]
func authored_eligible(prop:Dictionary)->bool:
	var n:=str(prop.get("name",""))
	return str(prop.get("type",""))=="building" and VISIBLE.has(str(prop.get("assetPath","")).get_file().get_basename()) and (n.begins_with("Market ") or n.begins_with("Eastgate ") or n.begins_with("Neighborhood "))
func eligible(prop:Dictionary)->bool:
	var n:=str(prop.get("editor_name",""))
	return str(prop.kind)=="building" and VISIBLE.has(str(prop.get("asset_path","")).get_file().get_basename()) and (n.begins_with("Market ") or n.begins_with("Eastgate ") or n.begins_with("Neighborhood "))
func pair_id(a:String,b:String)->String:
	return a+"|"+b if a<b else b+"|"+a

func prior_attached_pairs(prior:Dictionary)->Dictionary:
	var extents:Array=[]
	for key in prior:
		var prop:Dictionary=prior[key]
		var angle:=deg_to_rad(float(prop.rotation))
		var u:=Vector2.RIGHT.rotated(angle);var v:=Vector2.DOWN.rotated(angle)
		var center:=Vector2(prop.x,prop.y)
		var nominal:=Vector2(prop.assetSize[0],prop.assetSize[1])*float(prop.get("scale",1))*Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
		var texture:=Art.project_sprite(str(prop.assetPath))
		var rect:=Fit.collision_rect(texture,nominal,"building",str(prop.assetPath))
		var art:Array=VISIBLE[str(prop.assetPath).get_file().get_basename()]
		var x:=center.dot(u);var y:=center.dot(v)
		extents.append({"id":key,"angle":angle,"visible_min_u":x+float(art[0])*nominal.x,"visible_max_u":x+float(art[1])*nominal.x,
			"visible_max_v":y+float(art[3])*nominal.y,"native_min_u":x+rect.position.x,"native_max_u":x+rect.end.x,
			"native_min_v":y+rect.position.y,"native_max_v":y+rect.end.y})
	var pairs:Dictionary={}
	for i in extents.size():
		for j in range(i+1,extents.size()):
			var p:Dictionary=extents[i];var q:Dictionary=extents[j]
			if absf(wrapf(float(q.angle)-float(p.angle),-PI,PI))>.0026:continue
			var left:Dictionary=p if p.visible_min_u<q.visible_min_u else q
			var right:Dictionary=q if left==p else p
			var gap:float=float(right.visible_min_u)-float(left.visible_max_u)
			var fitted_gap:float=float(right.native_min_u)-float(left.native_max_u)
			var span:=minf(float(left.native_max_v),float(right.native_max_v))-maxf(float(left.native_min_v),float(right.native_min_v))
			if absf(gap)<=.07 and fitted_gap<=.001 and fitted_gap>=-.30 and absf(float(right.visible_max_v)-float(left.visible_max_v))<=.22 and span>=4.0:
				pairs[pair_id(str(p.id),str(q.id))]=true
	return pairs

func hit_key(hit:Dictionary)->String:
	if hit.is_empty() or not hit.collider is StaticBody2D:return ""
	var body:StaticBody2D=hit.collider
	var owner:Object=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
	return str(owner.get_meta("editor_prop_key","")) if is_instance_valid(owner) else ""
func contact_for(world:Node,car:VehicleController2D,from:Vector2,to:Vector2)->Dictionary:
	var query:=PhysicsRayQueryParameters2D.create(from*PPM,to*PPM,1,[car.get_rid()])
	return world.get_world_2d().direct_space_state.intersect_ray(query)
func physical_seam(world:Node,car:VehicleController2D,seam:Dictionary)->Dictionary:
	var u:Vector2=seam.u;var v:Vector2=seam.v
	var front:float=seam.front
	var start:Vector2=u*float(seam.center_u)+v*(front+8.0)
	var target:Vector2=u*float(seam.center_u)+v*(front-5.0)
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(start,-v));world.stream_at(car.global_position);await frames(10)
	var ray:=contact_for(world,car,start,target)
	var key:=hit_key(ray)
	if key not in [seam.a,seam.b]:
		return {"usable":false,"reason":"ray not first intended row shape","hit":key,"start":start,"target":target}
	var body_shape:CollisionShape2D=car.get_node("CollisionShape2D")
	var overlap:=PhysicsShapeQueryParameters2D.new();overlap.shape=body_shape.shape;overlap.transform=body_shape.global_transform
	overlap.collision_mask=1;overlap.exclude=[car.get_rid()]
	if not world.get_world_2d().direct_space_state.intersect_shape(overlap,16).is_empty():
		return {"usable":false,"reason":"initial car capsule obstructed","start":start}
	var crashes:Array=[];var signal_cb:=func(s:float,p:Vector2,_n:Vector2,_vel:Vector2):
		crashes.append({"speed":s,"point":p/PPM})
	car.crash_contact.connect(signal_cb)
	car.external_input=true;car.command=Vector4.ZERO;car.set_physics_process(true)
	var furthest:=0.0;var first_tick:=-1;var peak_speed:=0.0
	for frame in 1200:
		var speed:float=car.linear_velocity.length()
		peak_speed=maxf(peak_speed,speed)
		car.command=Vector4(.28 if speed<2.0 else (.13 if speed<3.4 else 0.0),.25 if speed>3.4 else 0.0,0.0,0.0)
		await physics_frame
		var progress:float=(start-car.global_position/PPM).dot(v);furthest=maxf(furthest,progress)
		if first_tick<0 and not crashes.is_empty():first_tick=frame
		if first_tick>=0 and frame-first_tick>=45:break
		if progress>10.0:break
	car.command=Vector4.ZERO;car.set_physics_process(false);car.crash_contact.disconnect(signal_cb)
	var end:=car.global_position/PPM;var first:Dictionary=crashes[0] if not crashes.is_empty() else {}
	var intended_contact:bool=not first.is_empty() and absf(Vector2(first.point).dot(u)-float(seam.center_u))<2.0 and absf(Vector2(first.point).dot(v)-front)<2.0
	return {"usable":true,"blocked":first_tick>=0 and intended_contact and furthest>=2.0 and furthest<8.7,
		"first_ray_key":key,"contact_count":crashes.size(),"first_contact":first,"moved_m":furthest,"peak_speed_mps":peak_speed,
		"start":start,"end":end,"front":front,"ids":[seam.a,seam.b]}
func render_assignment(node:Node,ids:Dictionary)->void:
	if node.get_script()==Scenery and node.is_visible_in_tree():
		for prop in node.prop_list:ids[Scenery.editor_key(prop)]=true
	for child in node.get_children():render_assignment(child,ids)
func verify_peak_cell(world:Node,car:VehicleController2D)->void:
	var peak_key:=""
	var peak_count:=0
	for key in world.data.chunks:
		var count:int=world.data.chunks[key].get("props",[]).size()
		if count>peak_count:peak_count=count;peak_key=str(key)
	if not check("dense_peak_chunk_exists",peak_count>=100,[peak_key,peak_count]):return
	var xy:=peak_key.split(",");var cell:=Vector2i(int(xy[0]),int(xy[1]))
	var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*PPM
	car.global_position=center;world.stream_at(center)
	if not world.chunks.has(cell):world._build_chunk(cell)
	await frames(8)
	var chunk:Node=world.chunks.get(cell)
	if not check("dense_peak_chunk_loaded",is_instance_valid(chunk) and chunk.stream_active and chunk.setup_complete,[cell,peak_count]):return
	var expected:Dictionary={};var excluded:Array=[]
	for index in world.data.chunks[peak_key].props:
		var prop:Dictionary=world.data.props[int(index)]
		var key:=Scenery.editor_key(prop)
		if prop.has("asset_path") and (not prop.get("asset_region",[]).is_empty() or Art.standalone_path(str(prop.asset_path)).is_empty()):
			excluded.append(key);continue
		expected[key]=prop
	var actual:Dictionary={}
	for prop in chunk.prop_list:actual[Scenery.editor_key(prop)]=prop
	var render_ids:Dictionary={};render_assignment(chunk,render_ids)
	check("dense_peak_chunk_all_props_loaded_and_render_assigned",excluded.is_empty() and expected.size()==peak_count and actual.size()==expected.size() and expected.keys().all(func(key):return actual.has(key) and render_ids.has(key)),
		{"peak":peak_count,"expected":expected.size(),"loaded":actual.size(),"render_assigned":render_ids.size(),"excluded":excluded,"missing_render":expected.keys().filter(func(key):return not render_ids.has(key))})
	var body:StaticBody2D=chunk.collider_body
	if not check("dense_peak_chunk_collision_body_active",is_instance_valid(body) and body.collision_layer==1):return
	var expected_solid:=0;var actual_solid:=0;var specials:Array=[];var misses:Array=[]
	var shapes:Dictionary={}
	for child in body.get_children():
		if child is CollisionShape2D and not child.disabled:
			shapes[str(child.get_meta("editor_prop_key",""))]=child
	for key in expected:
		var prop:Dictionary=expected[key]
		if not chunk._prop_has_collision(prop):continue
		if str(prop.kind)=="guardrail" or GarageGeometry.is_player_garage(prop):specials.append(key);continue
		expected_solid+=1
		var shape:CollisionShape2D=shapes.get(key)
		if not is_instance_valid(shape):misses.append(key);continue
		var query:=PhysicsPointQueryParameters2D.new();query.position=shape.global_position;query.collision_mask=1;query.exclude=[car.get_rid()]
		var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32)
		if hits.any(func(hit):return hit.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))==shape):actual_solid+=1
		else:misses.append(key)
	check("dense_peak_chunk_all_ordinary_solid_shapes_registered",actual_solid==expected_solid and misses.is_empty(),
		{"solid":expected_solid,"registered":actual_solid,"special_multi_shapes":specials,"missing":misses,"actual_build_ms":float(chunk.build_microseconds)/1000.0})
func actual_alley_pass(game:Node,world:Node,car:VehicleController2D,road_id:int,a:Vector2,b:Vector2,ar:int,br:int)->Dictionary:
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var planner:RefCounted=hud.waypoints.planner
	var plan:Dictionary=planner.plan_waypoint(a,b,Vector2.ZERO,0,0,ar,br)
	var roads:Array=[]
	for edge in plan.get("edges",[]):roads.append(int(planner.network.edges[edge].road))
	if not roads.has(road_id):return {"passed":false,"reason":"no legal route through intentional alley","roads":roads}
	var points:PackedVector2Array=plan.get("points_m",PackedVector2Array())
	if points.size()<2:return {"passed":false,"reason":"empty actual route"}
	var route:=PackedVector2Array()
	for v in points:route.append(v*PPM)
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(points[0],(points[1]-points[0]).normalized()))
	world.stream_at(car.global_position);await frames(15)
	var contacts:=0;var actual_contacts:Array=[]
	var cb:=func(speed:float,point:Vector2,_normal:Vector2,_vel:Vector2):actual_contacts.append([speed,point/PPM])
	car.crash_contact.connect(cb);car.external_input=true;car.set_physics_process(true)
	var driver:Node=Driver.new();driver.reaction_seconds=0;driver.throttle_limit=.32;driver.pace=.62;driver.cruise_speed_mps=10.0
	game.add_child(driver);driver.setup(car,route);driver.launch()
	var length:float=plan.length_m;var distance:=0.0;var previous:=car.global_position;var offroad:=0;var wrong_layer:=0;var used_alley:=false;var completed:=false
	for i in maxi(3000,ceili(length/3.0*120)):
		await physics_frame
		var p:Vector2=car.global_position
		distance+=p.distance_to(previous)/PPM;previous=p
		if str(world.surface_at(p).name)!="ASPHALT":offroad+=1
		if car.road_layer!=0:wrong_layer+=1
		# At Blackline's surface crossing there is also tunnel asphalt at
		# the same XY. Project onto the actual intended surface road only,
		# and verify the car never transitions to the underground layer.
		var road:Dictionary=Geometry.nearest_road(world,p,12.0,func(r:Dictionary,_q:Vector2)->bool:return int(r.id)==road_id)
		if car.road_layer==0 and int(road.get("road_id",-1))==road_id and float(road.get("distance_to_road_edge_m",INF))<=0.0:used_alley=true
		if not actual_contacts.is_empty():break
		if distance>=length*.85 and p.distance_to(route[-1])<3.0*PPM:completed=true;break
	driver.stop();driver.queue_free();car.set_physics_process(false);car.crash_contact.disconnect(cb)
	return {"passed":completed and used_alley and offroad==0 and wrong_layer==0 and actual_contacts.is_empty(),"distance_m":distance,"planned_m":length,"end":car.global_position/PPM,"target":route[-1]/PPM,"actual_alley":used_alley,"offroad":offroad,"wrong_layer":wrong_layer,"contacts":actual_contacts,"roads":roads}
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):printerr("FAIL isolated profile");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var active:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.MANIFEST))
	if descriptor!=active or Pub.current().id!="haven-reach.world.json":printerr("FAIL exact published Haven required");quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle;car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	await verify_peak_cell(world,car)
	var actual_visible:Dictionary={}
	for asset in VISIBLE:
		var path:String="Map Building Assets/Buildings/City Buildings/"+str(asset)+".png"
		var original:Texture2D=Art.project_sprite(path)
		if not check("original_visible_art_loaded_"+str(asset),original!=null and Art.display_sprite(path,original)==original):continue
		var bounds:=strong_visible_bounds(original)
		var exact:=bounds.size()==4
		if exact:
			for i in 4:exact=exact and absf(float(bounds[i])-float(VISIBLE[asset][i]))<.00001
		check("native_visible_edges_match_original_alpha_"+str(asset),exact,bounds)
		if exact:actual_visible[asset]=bounds
	if actual_visible.size()!=VISIBLE.size():quit(1);return
	var published_source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.current().source))
	var expected:Dictionary={}
	for p in published_source.props:
		if authored_eligible(p):expected["authored:"+str(p.id)]=p
	if not check("exact_prior_source_available",FileAccess.file_exists(PRIOR_SOURCE) and FileAccess.get_sha256(PRIOR_SOURCE)==PRIOR_SOURCE_SHA):quit(1);return
	var prior:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(PRIOR_SOURCE))
	var old_ids:Dictionary={};var missing_old:Array=[]
	for p in prior.props:
		if not authored_eligible(p):continue
		var key:="authored:"+str(p.id);old_ids[key]=true
		if not expected.has(key) or str(expected[key].assetPath)!=str(p.assetPath) or expected[key].rotation!=p.rotation:missing_old.append(key)
	check("all_prior_connected_original_units_and_facing_retained",old_ids.size()==115 and missing_old.is_empty(),[old_ids.size(),missing_old])
	var prior_uniform_source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/source-ced8f632375d8c385318.world.json"))
	var prior_uniform_ids:Dictionary={}
	for p in prior_uniform_source.props:
		if authored_eligible(p):prior_uniform_ids["authored:"+str(p.id)]=p
	check("all_474_original_attached_facade_ids_art_and_facing_retained",prior_uniform_ids.size()==474 and expected.size()==474 and prior_uniform_ids.keys().all(func(key):return expected.has(key) and expected[key].assetPath==prior_uniform_ids[key].assetPath and expected[key].rotation==prior_uniform_ids[key].rotation))
	var new_ids:Dictionary={}
	for id in expected:
		if not old_ids.has(id):new_ids[id]=true
	var bycell:Dictionary={};var rows:Array[Dictionary]=[]
	for prop in world.data.props:
		if not eligible(prop):continue
		var p:=Vector2(prop.p[0],prop.p[1]);var cell:=Vector2i((p/float(world.chunk_m)).floor())
		if not bycell.has(cell):bycell[cell]=[]
		bycell[cell].append(prop)
	for cell in bycell:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*PPM
		car.global_position=center;world.stream_at(center)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk) or not is_instance_valid(chunk.collider_body) or not chunk.stream_active:check("row_chunk_active_"+str(cell),false);continue
		var body:StaticBody2D=chunk.collider_body
		for prop in bycell[cell]:
			var key:="authored:"+str(prop.authoring_id)
			var found:CollisionShape2D=null
			for node in body.get_children():
				if node is CollisionShape2D and node.get_meta("editor_prop_key","")==key:found=node;break
			if found==null or found.disabled or not found.shape is RectangleShape2D:check("row_collider_missing_"+key,false);continue
			var query:=PhysicsPointQueryParameters2D.new();query.position=found.global_position;query.collision_mask=1;query.exclude=[car.get_rid()]
			var hits:Array[Dictionary]=world.get_world_2d().direct_space_state.intersect_point(query,32)
			if not hits.any(func(hit):return hit.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))==found):
				check("actual_native_collider_not_registered_"+key,false);continue
			var angle:=float(prop.angle);var u:=Vector2.RIGHT.rotated(angle);var v:=Vector2.DOWN.rotated(angle)
			var position:=Vector2(prop.p[0],prop.p[1]);var nominal:=Vector2(prop.size[0],prop.size[1])
			var box_center:=found.global_position/PPM;var size:Vector2=found.shape.size/PPM
			var visible:Array=actual_visible[str(prop.asset_path).get_file().get_basename()]
			var x:=position.dot(u);var y:=position.dot(v)
			rows.append({"id":key,"angle":angle,"u":u,"v":v,"position":position,
				"native_min_u":box_center.dot(u)-size.x*.5,"native_max_u":box_center.dot(u)+size.x*.5,
				"native_min_v":box_center.dot(v)-size.y*.5,"native_max_v":box_center.dot(v)+size.y*.5,
				"visible_min_u":x+float(visible[0])*nominal.x,"visible_max_u":x+float(visible[1])*nominal.x,
				"visible_min_v":y+float(visible[2])*nominal.y,"visible_max_v":y+float(visible[3])*nominal.y})
	var intended:=0
	for c in bycell:intended+=bycell[c].size()
	var actual_ids:Dictionary={}
	for row in rows:actual_ids[row.id]=row
	check("all_authored_skinny_unit_colliders_are_physically_registered",rows.size()==intended and intended==expected.size() and expected.keys().all(func(id):return actual_ids.has(id)),[rows.size(),intended,expected.size(),new_ids.size()])
	check("new_extended_original_art_units_added",new_ids.size()>=350,new_ids.size())
	var seams:Array[Dictionary]=[];var adjacency:Dictionary={};var bad:Array=[]
	for p in rows:adjacency[p.id]=[]
	for i in rows.size():
		for j in range(i+1,rows.size()):
			var p:Dictionary=rows[i];var q:Dictionary=rows[j]
			if absf(wrapf(float(q.angle)-float(p.angle),-PI,PI))>.0026:continue
			var left:Dictionary=p if float(p.visible_min_u)<float(q.visible_min_u) else q
			var right:Dictionary=q if left==p else p
			var visible_gap:=float(right.visible_min_u)-float(left.visible_max_u)
			var fitted_gap:=float(right.native_min_u)-float(left.native_max_u)
			var front_delta:=absf(float(right.visible_max_v)-float(left.visible_max_v))
			var span:=minf(float(left.native_max_v),float(right.native_max_v))-maxf(float(left.native_min_v),float(right.native_min_v))
			# Consider any visibly adjacent same-facing structures on the
			# same facade line; never silently drop a near-miss seam.
			if front_delta>1.0 or span<4.0 or visible_gap>1.0:continue
			var seam:Dictionary={"a":left.id,"b":right.id,"u":left.u,"v":left.v,"gap_visible_m":visible_gap,"gap_native_m":fitted_gap,
				"front_delta_m":front_delta,"depth_overlap_m":span,"center_u":(float(left.visible_max_u)+float(right.visible_min_u))*.5,
				"front":maxf(float(left.native_max_v),float(right.native_max_v)),"position":(Vector2(left.position)+Vector2(right.position))*.5}
			if absf(visible_gap)>.07 or fitted_gap>.001 or fitted_gap<-.30 or front_delta>.22:bad.append(seam);continue
			seams.append(seam);adjacency[left.id].append(right.id);adjacency[right.id].append(left.id)
	var groups:Array=[];var lengths:Array[float]=[];var seen:Dictionary={};var malformed_groups:Array=[]
	for id in adjacency:
		if seen.has(id):continue
		var stack:Array=[id];var members:Array=[]
		while not stack.is_empty():
			var key:String=stack.pop_back()
			if seen.has(key):continue
			seen[key]=true;members.append(key)
			for neighbor in adjacency[key]:
				if not seen.has(neighbor):stack.append(neighbor)
		groups.append(members.size())
		var endpoints:=0
		for member in members:
			var degree:int=adjacency[member].size()
			if degree==1:endpoints+=1
			if degree>2:malformed_groups.append(member)
		if members.size()>1 and endpoints!=2:malformed_groups.append(members[0])
		var lo:=INF;var hi:=-INF
		for member in members:
			lo=minf(lo,float(actual_ids[member].visible_min_u));hi=maxf(hi,float(actual_ids[member].visible_max_u))
		lengths.append(hi-lo)
	var units_in_rows:=0
	for size in groups:
		if int(size)>=3:units_in_rows+=int(size)
	var visible_gaps:Array=seams.map(func(s):return s.gap_visible_m);var native_gaps:Array=seams.map(func(s):return s.gap_native_m)
	lengths.sort()
	var total_length:=0.0;var long_rows:=0
	for length in lengths:
		total_length+=length
		if length>=40.0:long_rows+=1
	var median:=lengths[lengths.size()/2] if not lengths.is_empty() else 0.0
	print("SEAM STATS ",{"eligible":intended,"seams":seams.size(),"group_sizes":groups,"units_in_rows_3plus":units_in_rows,
		"visible_min":visible_gaps.min() if not visible_gaps.is_empty() else INF,"visible_max":visible_gaps.max() if not visible_gaps.is_empty() else INF,
		"native_min":native_gaps.min() if not native_gaps.is_empty() else INF,"native_max":native_gaps.max() if not native_gaps.is_empty() else INF,"total_visible_length_m":total_length,"median_row_length_m":median,"max_row_length_m":lengths.max() if not lengths.is_empty() else 0.0,"rows_40m_plus":long_rows,"new_units":new_ids.size()})
	check("attached_visible_and_native_edges_are_continuous_with_tiny_overlap",bad.is_empty() and seams.size()>86 and seams.size()==intended-groups.size() and malformed_groups.is_empty(),[bad,malformed_groups])
	check("eligible_storefronts_form_real_connected_rows",units_in_rows==intended,groups)
	check("all_100_rows_and_374_actual_seams_retained",groups.size()==100 and seams.size()==374)
	# Smaller canonical modules change metre totals, not the promise of
	# continuous long rows. Compare physical row span to actual opaque
	# module widths with the exact per-seam tolerance, instead of an old
	# total based on intentionally nonuniform padded sizes.
	var expected_length:=0.0
	for row in rows:expected_length+=float(row.visible_max_u)-float(row.visible_min_u)
	var expected_pairs:=prior_attached_pairs(prior_uniform_ids)
	var actual_pairs:Dictionary={}
	for seam in seams:actual_pairs[pair_id(str(seam.a),str(seam.b))]=true
	check("all_original_374_adjacent_pairs_remain_actual_shared_walls",expected_pairs.size()==374 and expected_pairs==actual_pairs,[expected_pairs.size(),actual_pairs.size()])
	check("long_street_facing_rows_keep_full_actual_module_coverage",int(groups.max())>=20 and absf(total_length-expected_length)<=.07*seams.size()+.1,[total_length,expected_length,median,long_rows,lengths.max()])
	check("compact_actual_player_model_loaded",Catalog.select(car,Catalog.find_by_id("acura-integra")))
	# Representative actual steering/drive at seams on different street
	# orientations. Positive ray check ensures we hit the intended shapes.
	var blocked:=0;var attempts:=0;var directions:Dictionary={};var new_attempts:=0
	# Attempt new extension seams first; don't pass a regression by testing
	# only the three original formerly attached groups.
	seams.sort_custom(func(a,b):return int(new_ids.has(a.a))+int(new_ids.has(a.b))>int(new_ids.has(b.a))+int(new_ids.has(b.b)))
	for seam in seams:
		var direction:Vector2=seam.v
		var key:=str(Vector2i(direction.round()))
		if directions.has(key):continue
		var result:Dictionary=await physical_seam(world,car,seam)
		if not bool(result.usable):continue
		attempts+=1;directions[key]=true
		if new_ids.has(seam.a) or new_ids.has(seam.b):new_attempts+=1
		if check("compact_cannot_drive_between_attached_buildings_"+str(attempts),bool(result.blocked),result):blocked+=1
		if attempts>=3:break
	check("three_real_compact_seam_attempts_blocked_including_new_extension",attempts>=3 and blocked==attempts and new_attempts>0,[attempts,blocked,new_attempts,directions.keys()])
	for case in [{"id":67,"a":Vector2(820,865),"b":Vector2(980,910),"ar":3,"br":4},{"id":68,"a":Vector2(710,1100),"b":Vector2(710,1250),"ar":9,"br":10}]:
		var result:Dictionary=await actual_alley_pass(game,world,car,int(case.id),case.a,case.b,int(case.ar),int(case.br))
		check("actual_compact_can_traverse_intentional_alley_"+str(case.id),bool(result.passed),result)
	# Two real roads authored to restore Blackline surface access. Follow
	# the normal navigation planner through actual junctions and ensure the
	# upper road does not accidentally join/drop into the tunnel.
	if world.data.roads.size()>=71:
		for case in [
			{"id":69,"a":Vector2(2100,850),"b":Vector2(2350,835),"ar":48,"br":53,"vehicle":"acura-integra"},
			{"id":70,"a":Vector2(2350,695),"b":Vector2(2570,695),"ar":53,"br":54,"vehicle":"ford-f150"}]:
			check("actual_surface_access_vehicle_loaded_"+str(case.id),Catalog.select(car,Catalog.find_by_id(str(case.vehicle))))
			var result:Dictionary=await actual_alley_pass(game,world,car,int(case.id),case.a,case.b,int(case.ar),int(case.br))
			check("actual_surface_access_route_stays_ground_clear_"+str(case.id),bool(result.passed),result)
	check("active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN ATTACHED ROWS: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(0 if failures==0 else 1)
