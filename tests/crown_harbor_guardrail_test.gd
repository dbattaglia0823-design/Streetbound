extends "res://tests/crown_harbor_drive_test.gd"
## Real authored harbor edge guards: inspect every registered fitted span,
## every layer mask, shared seams, and independent native player impacts.
## Vehicle transforms occur only at the legitimate starting pose of each
## independent maneuver; all acceleration, steering and contact use gameplay.
const Guard=preload("res://scripts/world/guardrail_geometry.gd")
const Prefix="prop-crown-ring-guard-"
const RoadPrefix="Crown Harbor Ring — "
var guards:Dictionary={}
var hit:Dictionary={}
var damage_events:=0
var contact_events:=0
func road_id(name:String)->int:
	for i in world.data.roads.size():
		if str(world.data.roads[i].name)==RoadPrefix+name:return i
	return -1
func expected_mask(layers:Array)->int:
	var bits:=0
	for layer in layers:bits|=Elevation.collision_bits(1,float(layer)*6.0)
	return bits
func stream_cell(cell:Vector2i)->bool:
	var point:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)
	car.global_position=point*PPM;car.reset_physics_interpolation();world.stream_at(car.global_position)
	if not world.chunks.has(cell):world._build_chunk(cell)
	await frames(4);record_stream()
	var chunk:Node=world.chunks.get(cell)
	return is_instance_valid(chunk) and chunk.stream_active
func shape_query(point:Vector2,layer:int,id:String)->Dictionary:
	var query:=PhysicsPointQueryParameters2D.new();query.position=point*PPM;query.collision_mask=Elevation.collision_bits(1,float(layer)*6.0);query.exclude=[car.get_rid()]
	for row in world.get_world_2d().direct_space_state.intersect_point(query,32):
		if not row.collider is StaticBody2D:continue
		var body:StaticBody2D=row.collider;var shape:Node=body.shape_owner_get_owner(body.shape_find_owner(int(row.shape)))
		if is_instance_valid(shape) and str(shape.get_meta("editor_prop_key",""))=="authored:"+id:
			return {"body":body,"shape":shape}
	return {}
func inspect_all_spans()->void:
	var by_cell:Dictionary={};var total:=0;var upper_props:=0;var dual_props:=0;var lower_ramp_art_props:=0
	for id in guards:
		var prop:Dictionary=guards[id];var path:=Guard.runtime_path_m(prop);var layers:Array[int]=[]
		for raw in prop.get("guardrail_layers",[0]):layers.append(int(raw))
		var axes:Array=prop.get("guardrail_scale",[1.0,1.0]);var width:=float(prop.get("guardrail_width",.65))*maxf(absf(float(axes[0])),absf(float(axes[1])))
		if layers.has(1):upper_props+=1
		if layers.size()==2:dual_props+=1
		var art_layer:int=Guard.artwork_layer(prop)
		if layers==[0] and art_layer==1:lower_ramp_art_props+=1
		for i in range(1,path.size()):
			var length:=path[i-1].distance_to(path[i]);if length<.05:continue
			var divisions:=maxi(1,ceili(length/Guard.MAX_COLLISION_SPAN_M))
			for k in divisions:
				var a:=path[i-1].lerp(path[i],float(k)/divisions);var b:=path[i-1].lerp(path[i],float(k+1)/divisions);var mid:Vector2=(a+b)*.5
				var cell:=Vector2i((mid/float(world.chunk_m)).floor())
				if not by_cell.has(cell):by_cell[cell]=[]
				by_cell[cell].append({"id":id,"point":mid,"layers":layers,"art_layer":art_layer,"width":width,"length":a.distance_to(b)+.04,"direction":(b-a).normalized()});total+=1
	var verified:=0;var errors:Array=[];var graded_art_cells:=0;var art_cells:=0;var art_props_verified:=0;var art_props_expected:=0
	for cell in by_cell:
		if not await stream_cell(cell):errors.append([cell,"missing active chunk"]);continue
		var chunk:Node=world.chunks[cell];var upper_expected:Dictionary={}
		for row in by_cell[cell]:
			var ok:=true;var wanted:int=expected_mask(row.layers)
			if row.art_layer==1:upper_expected[row.id]=true
			for layer in [-1,0,1,2]:
				var actual:=shape_query(row.point,layer,row.id)
				var required:bool=row.layers.has(layer)
				if required!=(not actual.is_empty()):ok=false;continue
				if actual.is_empty():continue
				var shape:CollisionShape2D=actual.shape;var body:StaticBody2D=actual.body
				if not shape.shape is RectangleShape2D or shape.disabled or body.collision_layer!=wanted:ok=false;continue
				var size:Vector2=shape.shape.size/PPM
				if absf(size.y-float(row.width))>.003 or absf(size.x-float(row.length))>.04 or absf(Vector2.RIGHT.rotated(shape.global_rotation).dot(row.direction))<.999:ok=false
			if ok:verified+=1
			elif errors.size()<20:errors.append([row.id,row.point,row.layers])
		if not upper_expected.is_empty():
			art_cells+=1
			var native_art:Node=chunk.find_child("GuardrailClipLayer_1",true,false)
			art_props_expected+=upper_expected.size()
			if is_instance_valid(native_art) and native_art is CanvasItem and native_art.visible and native_art.z_index>=21 and native_art.get_child_count()==1:
				graded_art_cells+=1
				var actual_art:Dictionary={}
				for prop in native_art.get_child(0).prop_list:actual_art[str(prop.get("authoring_id",""))]=true
				for id in upper_expected:
					if actual_art.has(id):art_props_verified+=1
	check("all_actual_guardrail_spans_exact_layer_and_fitted_shape",guards.size()>=60 and total>200 and verified==total and upper_props>15 and dual_props>=2,[guards.size(),total,verified,by_cell.size(),upper_props,dual_props,errors])
	check("real_upper_guardrail_art_present_in_active_chunks",art_cells>0 and graded_art_cells==art_cells and lower_ramp_art_props==4 and art_props_verified==art_props_expected,[art_cells,graded_art_cells,lower_ramp_art_props,art_props_expected,art_props_verified])
func closest_on_path(path:PackedVector2Array,point:Vector2)->Dictionary:
	var best:=INF;var result:Dictionary={};var station:=0.0
	for i in range(1,path.size()):
		var a:=path[i-1];var b:=path[i];var distance:=a.distance_to(b)
		if distance<.01:continue
		var q:=Geometry2D.get_closest_point_to_segment(point,a,b);var gap:=q.distance_to(point)
		if gap<best:best=gap;result={"point":q,"gap":gap,"station":station+a.distance_to(q),"tangent":(b-a).normalized()}
		station+=distance
	result["total"]=station
	return result
func target_for(side:String,anchor:Vector2,mode:String)->Dictionary:
	var best:=INF;var result:Dictionary={};var endpoint_map:Dictionary={}
	for id in guards:
		if not str(id).begins_with(Prefix+side+"-"):continue
		var prop:Dictionary=guards[id];var path:=Guard.runtime_path_m(prop)
		if path.size()<2:continue
		if mode=="prop_seam":
			for p in [path[0],path[-1]]:
				var key:=Vector2i((p*100.0).round())
				if not endpoint_map.has(key):endpoint_map[key]=[]
				endpoint_map[key].append({"id":id,"point":p,"layers":prop.get("guardrail_layers",[0])})
		elif mode=="chunk_seam":
			for i in range(1,path.size()):
				var a:=path[i-1];var b:=path[i]
				for axis in [0,1]:
					if absf(b[axis]-a[axis])<.01:continue
					var low:=ceili(minf(a[axis],b[axis])/float(world.chunk_m));var high:=floori(maxf(a[axis],b[axis])/float(world.chunk_m))
					for cell in range(low,high+1):
						var t:float=(float(cell)*float(world.chunk_m)-a[axis])/(b[axis]-a[axis])
						if t<0 or t>1:continue
						var p:=a.lerp(b,t);var distance:=p.distance_to(anchor)
						if distance<best:best=distance;result={"point":p,"ids":[id],"layers":prop.get("guardrail_layers",[0]),"axis":axis}
		else:
			var nearest:=closest_on_path(path,anchor)
			if not nearest.is_empty() and float(nearest.gap)<best:best=float(nearest.gap);result={"point":nearest.point,"ids":[id],"layers":prop.get("guardrail_layers",[0])}
	if mode=="prop_seam":
		for entries in endpoint_map.values():
			if entries.size()<2:continue
			var p:Vector2=entries[0].point;var distance:=p.distance_to(anchor)
			if distance<best:best=distance;result={"point":p,"ids":entries.map(func(x):return x.id),"layers":entries[0].layers}
	return result
func stations(path:PackedVector2Array)->PackedFloat64Array:
	var out:=PackedFloat64Array([0.0])
	for i in range(1,path.size()):out.append(out[-1]+path[i-1].distance_to(path[i]))
	return out
func place_on_road(id:int,point:Vector2,heading:Vector2)->bool:
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(point,heading));world.stream_at(car.global_position);await frames(8)
	var road:Dictionary=world.data.roads[id]
	var pose:=closest_on_path(road_path(id),point)
	if road.has("elevation"):
		var height:=Elevation.height_at(road,float(pose.station)/float(pose.total))
		if not car.reconcile_road_contact(id,height):return false
	else:
		if not car.reconcile_road_contact(-1,0.0):return false
	car.external_input=true;car.set_physics_process(true)
	return true
func impact_probe(spec:Dictionary)->void:
	var id:=road_id(str(spec.road));if not check("actual_impact_road_"+str(spec.label),id>=0):return
	var target:=target_for(str(spec.side),Vector2(spec.anchor),str(spec.mode))
	if not check("actual_target_guard_"+str(spec.label),not target.is_empty() and Vector2(target.point).distance_to(Vector2(spec.anchor))<145,target):return
	var path:=road_path(id);var pose:=closest_on_path(path,Vector2(target.point));var outward:Vector2=(Vector2(target.point)-Vector2(pose.point)).normalized()
	if not check("rail_at_real_pavement_edge_"+str(spec.label),float(pose.gap)>=10.3 and float(pose.gap)<=12.0,[pose.gap,target]):return
	if not check("real_impact_vehicle_"+str(spec.label),Catalog.select(car,Catalog.find_by_id(str(spec.car)))):return
	var rolling:bool=bool(spec.get("rolling",false));var start_point:Vector2=pose.point;var heading:=outward
	var line:=PackedVector2Array();var start_station:=float(pose.station)
	if rolling:
		var norms:=stations(path);start_station=maxf(5.0,float(pose.station)-95.0)
		line=Lane.slice_path(path,norms,start_station,minf(float(norms[-1]),float(pose.station)+20.0))
		start_point=line[0];heading=(line[1]-line[0]).normalized()
	if not check("real_initial_grade_contact_"+str(spec.label),await place_on_road(id,start_point,heading),[start_point,car.road_layer,car.elevation_m]):return
	hit={};contact_events=0;damage_events=0
	var entry_speed:=0.0;var min_height:=car.elevation_m;var max_height:=car.elevation_m;var bad_surface:=0;var actual_m:=0.0;var last:=car.global_position
	if rolling:
		var route_px:=PackedVector2Array();for p in line:route_px.append(p*PPM)
		var driver:=Driver.new();driver.reaction_seconds=0.0;driver.throttle_limit=1.0;driver.pace=1.0;driver.cruise_speed_mps=22.0
		game.add_child(driver);driver.setup(car,route_px);driver.launch()
		for tick in 1800:
			await physics_frame;actual_m+=car.global_position.distance_to(last)/PPM;last=car.global_position;record_stream()
			if contact_events>0:break
			if actual_m>=65.0 and car.linear_velocity.length()>=14.0:break
		driver.stop();driver.queue_free()
		entry_speed=car.linear_velocity.length()
		check("accelerated_real_road_entry_"+str(spec.label),entry_speed>=14.0 and contact_events==0,[entry_speed,actual_m,hit])
	var turn_sign:=signf(Vector2.RIGHT.rotated(car.rotation).dot(outward))
	if absf(turn_sign)<.1:turn_sign=1.0
	for tick in 540:
		car.command=Vector4(1.0,0.0,turn_sign*.92 if rolling else 0.0,0.0)
		await physics_frame;actual_m+=car.global_position.distance_to(last)/PPM;last=car.global_position;record_stream()
		min_height=minf(min_height,car.elevation_m);max_height=maxf(max_height,car.elevation_m)
		if str(car.surface) not in ["ASPHALT","CONCRETE"]:bad_surface+=1
		if contact_events>0:break
	var first_hit:=hit.duplicate(true)
	var separation:=INF
	if not first_hit.is_empty():
		separation=(car.global_position/PPM-Vector2(first_hit.point_m)).dot(Vector2(first_hit.normal))
	car.command=Vector4(0,1,0,0)
	for tick in 20:await physics_frame
	car.command=Vector4.ZERO;car.set_physics_process(false)
	var observed_id:=str(first_hit.get("owner",""));var correct:bool=observed_id.begins_with("authored:"+Prefix+str(spec.side)+"-")
	var exact_seam:bool=str(spec.mode)=="point" or (not first_hit.is_empty() and Vector2(first_hit.point_m).distance_to(Vector2(target.point))<2.5)
	check("actual_guardrail_collision_blocks_and_bounces_"+str(spec.label),correct and float(first_hit.get("speed_mps",0))>=2.0 and float(first_hit.get("post_normal",-99))>=-.1 and separation>=.25 and bad_surface==0 and damage_events>0 and exact_seam,[first_hit,target,separation,actual_m,bad_surface,damage_events,entry_speed,min_height,max_height,exact_seam])
func baseline_clamp()->void:
	var id:=road_id("Crown Bay causeway");var pose:=closest_on_path(road_path(id),Vector2(3740,1940));var outward:Vector2=Vector2(pose.tangent).orthogonal()
	Catalog.select(car,Catalog.find_by_id("acura-integra"))
	if not await place_on_road(id,pose.point,outward):quit(1);return
	hit={};contact_events=0;damage_events=0;var gap:=0.0
	for i in 360:
		car.command=Vector4(1,0,0,0);await physics_frame;gap=maxf(gap,(car.global_position/PPM-Vector2(pose.point)).dot(outward))
		if contact_events>0:break
	car.command=Vector4.ZERO;car.set_physics_process(false)
	check("prior_elevation_clamp_without_visible_collision",contact_events==0 and gap>8 and gap<10.3 and car.road_layer==1,[gap,contact_events,damage_events,car.elevation_m])
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("exact_crown_catalog_candidate",not candidate.is_empty()):finish();return
	var baseline:bool="--baseline" in OS.get_cmdline_user_args()
	if baseline:
		var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json"))
		descriptor.archive="res://worlds/published/world-abb4f54d0225dae55be7.world.json";descriptor.source="res://worlds/published/source-abb4f54d0225dae55be7.world.json";descriptor.source_sha256=FileAccess.get_sha256(descriptor.source)
		candidate=Publication.resolve_manifest(descriptor)
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("real_published_game_scene",world.initialization_complete and is_instance_valid(car)):finish();return
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.damage_contact.connect(func(_speed:float,_point:Vector2,_normal:Vector2,_velocity:Vector2):damage_events+=1)
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,pre:Vector2):
		contact_events+=1
		if not hit.is_empty():return
		var ray:=PhysicsRayQueryParameters2D.create(point+normal*PPM*.25,point-normal*PPM*.7,car.collision_mask,[car.get_rid()]);var row:=world.get_world_2d().direct_space_state.intersect_ray(ray)
		hit={"point_m":point/PPM,"normal":normal,"speed_mps":speed,"pre_normal":pre.dot(normal),"post_normal":car.linear_velocity.dot(normal),"road_layer":car.road_layer,"height_m":car.elevation_m,"car_mask":car.collision_mask}
		if not row.is_empty() and row.collider is StaticBody2D:
			var body:StaticBody2D=row.collider;var shape:Node=body.shape_owner_get_owner(body.shape_find_owner(int(row.shape)))
			hit["owner"]=str(shape.get_meta("editor_prop_key","")) if is_instance_valid(shape) else ""
			hit["body_mask"]=body.collision_layer)
	for p in world.data.props:
		if str(p.get("authoring_id","" )).begins_with(Prefix):guards[str(p.authoring_id)]=p
	if baseline:await baseline_clamp()
	else:
		if not "--impacts-only" in OS.get_cmdline_user_args():await inspect_all_spans()
		if not "--spans-only" in OS.get_cmdline_user_args():
			for spec in [
				{"label":"north_surface_outer","road":"East approach","side":"outer","anchor":Vector2(4145,705),"mode":"point","car":"acura-integra"},
				{"label":"causeway_rolling_outer","road":"Crown Bay causeway","side":"outer","anchor":Vector2(3730,1950),"mode":"point","car":"ford-f150","rolling":true},
				{"label":"causeway_inner_curve","road":"Crown Bay causeway","side":"inner","anchor":Vector2(4130,1375),"mode":"point","car":"acura-integra"},
				{"label":"causeway_prop_seam_outer","road":"Crown Bay causeway","side":"outer","anchor":Vector2(3560,2190),"mode":"prop_seam","car":"acura-integra"},
				{"label":"causeway_chunk_seam_inner","road":"Crown Bay causeway","side":"inner","anchor":Vector2(3350,2420),"mode":"chunk_seam","car":"ford-f150"},
				{"label":"north_ramp_dual_layer_outer","road":"North causeway ramp","side":"outer","anchor":Vector2(4145,1125),"mode":"point","car":"ford-f150"},
				{"label":"south_ramp_upper_inner","road":"South causeway ramp","side":"inner","anchor":Vector2(2580,2845),"mode":"point","car":"acura-integra"},
				{"label":"south_surface_rolling_outer","road":"Southern expressway","side":"outer","anchor":Vector2(1900,2845),"mode":"point","car":"ford-f150","rolling":true}
			]:await impact_probe(spec)
	check("bounded_guardrail_streaming_no_missing_chunks",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.failed_chunks])
	check("immutable_play_and_catalog_preserved",original.keys().all(func(path):return signature(path)==original[path]))
	game.queue_free();await frames(3);game=null
	print("CROWN HARBOR GUARDRAILS: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
