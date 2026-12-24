extends SceneTree
## Real native published-world validation with original PLAY map untouched.
const Publication=preload("res://scripts/world/world_publication.gd")
const Editor=preload("res://scripts/dev/native_map_edit_session.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Markers=preload("res://scripts/world/authored_marker_rules.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Robbery=preload("res://scripts/robbery/robbery_session.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Access=preload("res://scripts/world/parking_access.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Art=preload("res://scripts/world/coast_art.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const GarageGeometry=preload("res://scripts/world/garage_geometry.gd")
const PPM:=20.0
const MapId="crown-harbor.world.json"
var failures:=0
var game:Node
var world:MorrowCoast
var car:VehicleController2D
var planner:RefCounted
var graph:RefCounted
var marker_index:Dictionary={}
var original:Dictionary={}
var candidate:Dictionary={}
var source:Dictionary={}
var peak_active:=0
var peak_resident:=0
var collision_cells:Dictionary={}
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)]);if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func v(raw:Array)->Vector2:return Vector2(float(raw[0]),float(raw[1]))
func marker_point(row:Dictionary)->Vector2:return Vector2(float(row.x),float(row.y))
func world_point(prop:Dictionary,point:Vector2)->Vector2:return v(prop.p)+point.rotated(float(prop.angle))
func record_stream()->void:
	peak_active=maxi(peak_active,world.active_chunk_count());peak_resident=maxi(peak_resident,world.chunks.size())
func load_at(position_m:Vector2,layer:int=0)->bool:
	car.global_position=position_m*PPM;car.linear_velocity=Vector2.ZERO;car.reset_physics_interpolation()
	world.stream_at(car.global_position)
	var cell:=Vector2i((position_m/float(world.chunk_m)).floor())
	if not world.chunks.has(cell):world._build_chunk(cell)
	await frames(5);record_stream()
	var chunk:Node=world.chunks.get(cell)
	if not is_instance_valid(chunk) or not chunk.stream_active:return false
	# Register a positive physics control in each available collision-bearing cell.
	if not collision_cells.has(cell) and is_instance_valid(chunk.collider_body):
		var body:StaticBody2D=chunk.collider_body;var total:=0
		for shape in body.get_children():
			if not shape is CollisionShape2D or shape.disabled or shape.shape is SegmentShape2D:continue
			total+=1
			var query:=PhysicsPointQueryParameters2D.new();query.position=shape.global_position;query.collision_mask=body.collision_layer;query.exclude=[car.get_rid()]
			var hits:=world.get_world_2d().direct_space_state.intersect_point(query,32)
			if hits.any(func(h):return h.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(h.shape)))==shape):collision_cells[cell]=true;break
		if total>0 and not collision_cells.has(cell):return false
	return Objective.supported(world,position_m,layer)
func clear_point(position_m:Vector2,layer:int=0)->bool:
	var query:=PhysicsPointQueryParameters2D.new();query.position=position_m*PPM;query.collision_mask=Elevation.collision_bits(1,float(layer)*6.0);query.exclude=[car.get_rid()]
	for hit in world.get_world_2d().direct_space_state.intersect_point(query,32):
		if hit.collider is StaticBody2D:return false
	return true
func clear_slot(slot:Dictionary,layer:int=0)->bool:
	var query:=PhysicsShapeQueryParameters2D.new();var box:=RectangleShape2D.new();box.size=Grid.CAR_SIZE_M*PPM;query.shape=box
	query.transform=Transform2D(Grid.angle(slot),Grid.point(slot)*PPM);query.collision_mask=Elevation.collision_bits(1,float(layer)*6.0);query.exclude=[car.get_rid()]
	for hit in world.get_world_2d().direct_space_state.intersect_shape(query,32):
		if hit.collider is StaticBody2D:return false
	return true
func signature(path:String)->String:return FileAccess.get_sha256(path)
func finish()->void:
	check("no_existing_catalog_or_play_archive_changed",original.keys().all(func(path):return signature(path)==original[path]))
	if is_instance_valid(game):game.queue_free();await frames(3)
	print("CROWN HARBOR NATIVE MAP: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
func connected_roads()->bool:
	var adjacent:Dictionary={}
	for edge in graph.edges:
		var road:=int(edge.road)
		if not adjacent.has(road):adjacent[road]={}
		for raw in edge.next:
			var other:=int(graph.edges[int(raw)].road)
			if not adjacent.has(other):adjacent[other]={}
			adjacent[road][other]=true;adjacent[other][road]=true
	if adjacent.is_empty():return false
	var pending:Array=[adjacent.keys()[0]];var seen:Dictionary={}
	while not pending.is_empty():
		var id:int=pending.pop_back()
		if seen.has(id):continue
		seen[id]=true
		for other in adjacent[id]:
			if not seen.has(other):pending.append(other)
	var missing:Array=[]
	for i in world.data.roads.size():
		if str(world.data.roads[i].kind)!="railway" and not seen.has(i):missing.append([i,world.data.roads[i].name])
	return check("every_drivable_road_in_one_real_lane_transition_component",missing.is_empty(),[seen.size(),world.data.roads.size(),missing])
func route_ok(start:Dictionary,finish_marker:Dictionary)->bool:
	var plan:Dictionary=planner.plan(marker_point(start),marker_point(finish_marker),Vector2.ZERO,"","",Objective.marker_layer(start),Objective.marker_layer(finish_marker))
	return not plan.is_empty() and float(plan.length_m)>0 and float(plan.start_access_distance_m)<=45 and float(plan.access_distance_m)<=45
func inspect_districts()->void:
	var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/crown-harbor-physical.json"))
	var anchors:Dictionary=fixture.district_anchors
	var hub:=v(anchors.downtown)
	for district in anchors:
		var at:=v(anchors[district]);if at==hub:continue
		var out:Dictionary=planner.plan(hub,at)
		var back:Dictionary=planner.plan(at,hub)
		check("legal_bidirectional_cross_district_route_"+str(district),not out.is_empty() and not back.is_empty() and float(out.access_distance_m)<15 and float(back.start_access_distance_m)<15,[out.get("length_m",0),back.get("length_m",0)])
	var counts:Dictionary={}
	var regions:Dictionary={"mountain":Rect2(80,80,1320,770),"forest_rally":Rect2(1450,80,1250,770),"motorsport":Rect2(2780,80,1330,770),"downtown":Rect2(300,900,1680,1260),"harbor":Rect2(510,2220,2350,570),"beach":Rect2(3000,1740,1140,1060)}
	for district in regions:
		var rect:Rect2=regions[district];var props:=0;var roads:=0
		for prop in source.props:
			if rect.has_point(marker_point(prop)):props+=1
		for road in world.data.roads:
			if road.points.any(func(p):return rect.has_point(v(p))):roads+=1
		counts[district]=[props,roads]
		check("authored_district_has_real_scenery_and_roads_"+district,props>=10 and roads>=2,counts[district])
	var materials:Dictionary={}
	for road in world.data.roads:materials[str(road.surface)]=true
	check("real_asphalt_loose_rally_and_track_materials",materials.has("ASPHALT") and (materials.has("DIRT") or materials.has("GRAVEL")) and world.data.roads.any(func(r):return str(r.kind)=="track"),materials.keys())
func inspect_routes()->void:
	for race in world.data.editor_races:
		var points:Array=race.points;var count:int=points.size() if str(race.mode)=="circuit" else points.size()-1
		var route_m:=0.0;var straight_m:=0.0;var access:=0.0;var legal:=true
		for i in count:
			var a:Dictionary=points[i];var b:Dictionary=points[(i+1)%points.size()]
			var from:=marker_point(a);var to:=marker_point(b);straight_m+=from.distance_to(to)
			var planned:Dictionary=planner.plan(from,to,(to-from).normalized(),"","",Objective.point_layer(a),Objective.point_layer(b))
			if planned.is_empty():legal=false;continue
			route_m+=float(planned.length_m);access=maxf(access,maxf(float(planned.start_access_distance_m),float(planned.access_distance_m)))
		check("native_directed_race_route_"+str(race.id),legal and route_m>=100 and straight_m>0 and route_m/straight_m<2.5 and access<=25.0,[route_m,straight_m,access])
		var slots:Array=[Grid.player_slot(race)];slots.append_array(race.get("enemy_starts",[]))
		var grid_ok:=Grid.valid_grid(race,float(world.data.size[0]),float(world.data.size[1]))
		var layer:=Objective.point_layer(points[0])
		for slot in slots:
			var at:=Grid.point(slot)
			if not await load_at(at,layer):grid_ok=false;continue
			if not clear_slot(slot,layer):grid_ok=false
			if layer==0 and world.nearest_road_at(at*PPM,12).is_empty():grid_ok=false
		check("actual_race_grid_supported_and_clear_"+str(race.id),grid_ok,slots.size())
	var offers:=0;var tiers:Dictionary={}
	for contact in marker_index.values():
		for offer in contact.get("properties",{}).get("offers",[]):
			offers+=1;var destination:Dictionary=marker_index.get(str(offer.destination_marker_id),{})
			if not check("legal_offer_destination_"+str(offer.id),not destination.is_empty() and route_ok(contact,destination)):continue
			if str(offer.kind)!="robbery":continue
			var actual:=Robbery.new();var reward:int=int(Rules.configured_reward("robbery",offer).cash)
			check("real_supported_robbery_minigame_"+str(offer.id),Rules.valid_offer(offer,contact,marker_index) and Robbery.supports(offer) and actual.begin(offer,reward,42,1.0,850) and not actual.stations.is_empty())
			tiers[str(actual.tier)]=true
			for id in Rules.robbery_target_ids(offer):
				var target:Dictionary=marker_index.get(str(id),{})
				check("legal_route_through_robbery_site_"+str(id),not target.is_empty() and route_ok(contact,target) and route_ok(target,destination))
	check("meaningful_authored_contract_catalog",offers>=5 and tiers.size()==5,[offers,tiers.keys()])
func inspect_markers()->void:
	var services:=0;var garages:=0;var free_travel:=0;var source_markers:Node=game.authored_map_markers
	for marker in marker_index.values():
		if str(marker.type) not in ["garage","contract_contact","robbery_target","contract_dropoff","dealership","fuel","player_spawn","arrested_spawn"]:continue
		services+=1;var at:=marker_point(marker);var layer:=Objective.marker_layer(marker)
		var loaded:=await load_at(at,layer)
		check("native_interaction_point_clear_"+str(marker.id),loaded and clear_point(at,layer),[marker.type,at,layer])
		if str(marker.type)=="garage":
			garages+=1
			if source_markers.travel_entitled(marker,false):
				var pose:Dictionary=source_markers.travel_pose(str(marker.id),car)
				check("entitled_garage_has_real_clear_travel_pose_"+str(marker.id),not pose.is_empty(),pose)
				if not pose.is_empty():free_travel+=1
	check("garage_and_service_markers_are_playable",services>=15 and garages>=2 and free_travel>0,[services,garages,free_travel])
func exercise_real_race_start()->void:
	var wallet:VehicleOwnership=game.vehicle_ownership
	wallet.player_xp=100000;wallet.car_xp[wallet.active_id]=100000;wallet.underground_reputation=1000
	var staged:=false;var reasons:Array=[]
	for race in game.extra_races:
		if race.definition.get("enemy_starts",[]).is_empty() or Objective.point_layer(race.definition.points[0])!=0:continue
		var slot:=Grid.player_slot(race.definition)
		Grid.teleport(car,slot);car.reconcile_road_contact(-1,0.0);world.stream_at(car.global_position);await frames(10)
		if not race.can_stage():reasons.append([race.definition.id,race._lock_reason()]);continue
		var before:int=wallet.balance
		var launched:bool=race.start_race()
		if launched:
			staged=race.rivals.size()==race.definition.enemy_starts.size() and race.quit_race() and race.rivals.is_empty() and wallet.balance==before
			if staged:break
	check("actual_native_authored_grid_stages_real_rivals_without_unearned_rewards",staged,reasons)
func inspect_lots()->void:
	var total:=0;var connected:=0;var clear:=0;var stalls:=0;var blocked:Array=[]
	for prop in world.data.props:
		if str(prop.kind)!="lot":continue
		total+=1;var bays:=Access.stall_layout(prop);stalls+=bays.size()
		var access:Dictionary=prop.get("road_access",{})
		if access.is_empty() or bays.size()<2:blocked.append([prop.authoring_id,"no access or bays"]);continue
		connected+=1
		var road:=world_point(prop,v(access.road));var entry:=world_point(prop,v(access.entry));var normal:Vector2=(entry-road).normalized();var tangent:=normal.orthogonal()
		if not await load_at(road):blocked.append([prop.authoring_id,"collision chunk unavailable"]);continue
		var ok:=true
		var samples:=maxi(1,ceili(road.distance_to(entry)+1.0))
		for i in samples+1:
			var p:=road.lerp(entry+normal,float(i)/samples)
			for offset in [-1.3,0.0,1.3]:
				var at:=p+tangent*float(offset);var surf:=world.surface_at(at*PPM)
				if str(surf.name)!="ASPHALT" or float(surf.grip)<.999 or not clear_point(at):ok=false
		if ok:clear+=1
		else:blocked.append([prop.authoring_id,"not full grip or obstructed",road,entry])
	var authored:int=source.props.filter(func(p):return str(p.type)=="parking").size()
	check("every_authored_parking_lot_has_real_bays_and_clear_paved_entrance",total==authored and total>=15 and connected==total and clear==total and stalls>=60,[authored,total,connected,clear,stalls,blocked.slice(0,12)])
## Real native vehicle art dimensions and actual capsule collider at marked
## parking bays; representative commercial + private lots, not a claim that
## every compact private driveway is designed for a full-size pickup.
func inspect_vehicle_parking_fit()->void:
	for spec in [["prop-ch-lot-convenience","ford-f150"],["prop-ch-drive-300-900-0","ford-fiesta"]]:
		var lot:Dictionary={}
		for prop in world.data.props:
			if str(prop.get("authoring_id",""))==spec[0]:lot=prop;break
		if not check("parking_fit_has_authored_lot_"+str(spec[1]),not lot.is_empty()):continue
		var entry:Dictionary=Catalog.find_by_id(spec[1])
		if not check("parking_fit_actual_car_"+str(spec[1]),Catalog.select(car,entry)):continue
		var collider:CollisionShape2D=car.get_node("CollisionShape2D")
		var body:Vector2=Catalog.display_size_px(entry)/PPM
		var fit:=false
		var fit_pos:=Vector2.ZERO
		for stall in Access.stall_layout(lot):
			var corners:PackedVector2Array=stall.corners
			if corners[0].distance_to(corners[1])<body.y or corners[1].distance_to(corners[2])<body.x:continue
			var center:=world_point(lot,(Vector2(stall.head)+Vector2(stall.open))*.5)
			var forward:Vector2=(Vector2(stall.head)-Vector2(stall.open)).normalized().rotated(float(lot.angle))
			if not await load_at(center):continue
			var query:=PhysicsShapeQueryParameters2D.new()
			query.shape=collider.shape
			query.transform=Transform2D(Grid.angle(Grid.pose(center,forward)),center*PPM)
			query.collision_mask=1
			query.exclude=[car.get_rid()]
			var clear:=not world.get_world_2d().direct_space_state.intersect_shape(query,32).any(func(hit):return hit.collider is StaticBody2D)
			if clear and str(world.surface_at(center*PPM).name)=="ASPHALT":fit=true;fit_pos=center;break
		check("actual_painted_bay_fits_visible_body_and_live_collider_"+str(spec[1]),fit,[body,fit_pos])
func inspect_buildings()->void:
	var bycell:Dictionary={};var total:=0
	for prop in world.data.props:
		if not Fit.is_building_kind(str(prop.kind)) or not bool(prop.get("solid",false)) or str(prop.get("authoring_id","" )).is_empty():continue
		var cell:=Vector2i((v(prop.p)/float(world.chunk_m)).floor())
		if not bycell.has(cell):bycell[cell]=[]
		bycell[cell].append(prop);total+=1
	var fitted:=0;var absent:Array=[]
	for cell in bycell:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)
		if not await load_at(center):absent.append([cell,"unloaded cell"]);continue
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk.collider_body):absent.append([cell,"missing body"]);continue
		var owner:StaticBody2D=chunk.collider_body;var shapes:Dictionary={}
		for child in owner.get_children():
			if child is CollisionShape2D:shapes[str(child.get_meta("editor_prop_key",""))]=child
		for prop in bycell[cell]:
			var id:="authored:"+str(prop.authoring_id)
			if GarageGeometry.is_player_garage(prop):
				var walls_ok:=true
				for rect in GarageGeometry.wall_rects(GarageGeometry.size_of(prop)):
					var target:=v(prop.p)*PPM+rect.get_center().rotated(float(prop.angle))*PPM
					var q:=PhysicsPointQueryParameters2D.new();q.position=target;q.collision_mask=owner.collision_layer
					var hits:=world.get_world_2d().direct_space_state.intersect_point(q,32)
					var wall:=hits.any(func(h):
						if h.collider!=owner:return false
						var child:Node=owner.shape_owner_get_owner(owner.shape_find_owner(int(h.shape)))
						return child is CollisionShape2D and child.shape is RectangleShape2D and child.global_position.distance_to(target)<.1 and child.shape.size.distance_to(rect.size*PPM)<.1)
					walls_ok=walls_ok and wall
				if walls_ok:fitted+=1
				else:absent.append([id,"garage walls"])
				continue
			var shape:CollisionShape2D=shapes.get(id)
			if not is_instance_valid(shape) or shape.disabled or not shape.shape is RectangleShape2D:absent.append(id);continue
			var query:=PhysicsPointQueryParameters2D.new();query.position=shape.global_position;query.collision_mask=owner.collision_layer;query.exclude=[car.get_rid()]
			var hits:=world.get_world_2d().direct_space_state.intersect_point(query,32)
			var actual:bool=hits.any(func(h):return h.collider==owner and owner.shape_owner_get_owner(owner.shape_find_owner(int(h.shape)))==shape)
			var expected:=Rect2(-v(prop.size)*PPM*.5,v(prop.size)*PPM)
			if Fit.uses_collision_fit(str(prop.kind),str(prop.get("asset_path",""))) and not prop.has("downtown_pilot_style"):
				var tex:Texture2D=Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[])) if prop.has("asset_path") else Art.sprite_for_prop(prop)
				expected=Fit.collision_rect(tex,v(prop.size)*PPM,str(prop.kind),str(prop.get("asset_path","")))
			var actual_center:=v(prop.p)*PPM+expected.get_center().rotated(float(prop.angle))
			if not actual or shape.shape.size.distance_to(expected.size)>.1 or shape.global_position.distance_to(actual_center)>.1:absent.append(id)
			else:fitted+=1
	check("all_real_solid_authored_buildings_and_landmarks_have_registered_fitted_colliders",total>=200 and fitted==total,[total,fitted,bycell.size(),absent.slice(0,20),absent.size()])
func render_assignment(node:Node,ids:Dictionary)->void:
	if node.get_script()==Scenery and node.is_visible_in_tree():
		for prop in node.prop_list:ids[Scenery.editor_key(prop)]=true
	for child in node.get_children():render_assignment(child,ids)
func inspect_peak_cell()->void:
	var key:="";var peak:=0
	for cell in world.data.chunks:
		var count:int=world.data.chunks[cell].get("props",[]).size()
		if count>peak:peak=count;key=str(cell)
	if not check("real_peak_dense_chunk_exists",peak>=60,[key,peak]):return
	var xy:=key.split(",");var cell:=Vector2i(int(xy[0]),int(xy[1]));var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)
	if not await load_at(center):check("peak_chunk_physically_loaded",false,key);return
	var chunk:Node=world.chunks.get(cell);var assigned:Dictionary={};render_assignment(chunk,assigned)
	var expected:Dictionary={};var actual:Dictionary={}
	for index in world.data.chunks[key].props:
		var prop:Dictionary=world.data.props[int(index)];expected[Scenery.editor_key(prop)]=true
	for prop in chunk.prop_list:actual[Scenery.editor_key(prop)]=true
	var misses:=expected.keys().filter(func(id):return not actual.has(id) or not assigned.has(id))
	check("peak_chunk_every_authored_prop_loaded_and_visibly_render_assigned",chunk.setup_complete and expected.size()==peak and actual.size()==peak and misses.is_empty(),[key,peak,actual.size(),assigned.size(),misses.slice(0,12),float(chunk.build_microseconds)/1000.0])
func inspect_crown_landmarks()->void:
	var bycell:Dictionary={};var assets:Dictionary={};var total:=0;var verified:=0;var solid_count:=0;var misses:Array=[]
	for prop in world.data.props:
		var path:=str(prop.get("asset_path",""))
		if "/Crown Harbor/" not in path:continue
		assets[path.get_file()]=int(assets.get(path.get_file(),0))+1;total+=1
		var cell:=Vector2i((v(prop.p)/float(world.chunk_m)).floor())
		if not bycell.has(cell):bycell[cell]=[]
		bycell[cell].append(prop)
	for cell in bycell:
		var center:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)
		if not await load_at(center):misses.append([cell,"unloaded"]);continue
		var chunk:Node=world.chunks.get(cell);var assigned:Dictionary={};render_assignment(chunk,assigned)
		var shapes:Dictionary={};var body:StaticBody2D=chunk.collider_body
		if is_instance_valid(body):
			for child in body.get_children():
				if child is CollisionShape2D:shapes[str(child.get_meta("editor_prop_key",""))]=child
		for prop in bycell[cell]:
			var identity:=Scenery.editor_key(prop)
			if not assigned.has(identity):misses.append([identity,"not rendered"]);continue
			if chunk._prop_has_collision(prop):
				solid_count+=1
				var shape:CollisionShape2D=shapes.get(identity)
				if not is_instance_valid(shape) or not shape.shape is RectangleShape2D:misses.append([identity,"missing solid shape"]);continue
				var expected:=Rect2(-v(prop.size)*PPM*.5,v(prop.size)*PPM)
				if Fit.uses_collision_fit(str(prop.kind),str(prop.asset_path)):
					expected=Fit.collision_rect(Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[])),v(prop.size)*PPM,str(prop.kind),str(prop.asset_path))
				var query:=PhysicsPointQueryParameters2D.new();query.position=shape.global_position;query.collision_mask=body.collision_layer
				var hits:=world.get_world_2d().direct_space_state.intersect_point(query,32)
				if shape.shape.size.distance_to(expected.size)>.1 or not hits.any(func(hit):return hit.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))==shape):misses.append([identity,"actual collision mismatch"]);continue
			elif shapes.has(identity):misses.append([identity,"unexpected decorative collider"]);continue
			verified+=1
	check("all_six_new_crown_landmark_art_types_are_actual_rendered_native_props",assets.size()==6 and total>=20 and total==verified and solid_count>0,[assets,verified,total,solid_count,misses])
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("actual_verified_catalog_candidate",not candidate.is_empty() and str(Publication.current().name)=="Testing Map"):finish();return
	var editor:=Editor.new()
	if not check("native_source_can_be_edited",editor.load_source("res://map-editor/maps/crown-harbor.world.json"),editor.last_error):
		# Continue independent baked-world diagnostics even when the source is
		# invalid. The failure remains mandatory and this never opens the editor.
		source=JSON.parse_string(FileAccess.get_file_as_string(str(candidate.source)))
	else:source=editor.doc
	check("exact_baked_source_checksum",signature(str(candidate.source))==signature("res://map-editor/maps/crown-harbor.world.json") and str(candidate.source_sha256)==signature(str(candidate.source)))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("actual_native_published_world_loaded",world.initialization_complete and world.archive_audit.compatible and str(world.data.editor_world_id)==MapId and game.published_game_world and is_instance_valid(car)):finish();return
	car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic")
	check("complete_native_roads_props_races_and_markers",world.data.roads.size()==source.roads.size() and world.data.props.size()>=source.props.size() and world.data.editor_races.size()==source.races.size() and world.data.editor_game_markers.size()==source.markers.size() and game.extra_races.size()==source.races.size(),[world.data.roads.size(),world.data.props.size(),game.extra_races.size(),world.data.editor_game_markers.size()])
	check("actual_marker_links_valid",Markers.valid_links(world.data.editor_game_markers,world.data.editor_races,world.data.editor_dealerships))
	check("real_ambient_traffic_network",traffic.network.edges.size()>100 and traffic.network.connector_count>60,[traffic.network.edges.size(),traffic.network.connector_count])
	traffic.enabled=false;traffic.clear_traffic()
	for marker in world.data.editor_game_markers:marker_index[str(marker.id)]=marker
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	connected_roads()
	inspect_districts()
	await inspect_routes()
	await exercise_real_race_start()
	await inspect_markers()
	await inspect_lots()
	await inspect_vehicle_parking_fit()
	await inspect_buildings()
	await inspect_peak_cell()
	await inspect_crown_landmarks()
	check("bounded_streaming_and_no_missing_chunks",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty() and collision_cells.size()>10,[peak_active,peak_resident,collision_cells.size(),world.max_chunk_build_usec,world.failed_chunks])
	finish()
