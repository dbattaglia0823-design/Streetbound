extends SceneTree
## Requires exact published Haven in a disposable isolated profile. Baseline
## mode only measures the prior disconnected lots, without claiming success.
const Pub=preload("res://scripts/world/world_publication.gd")
const Access=preload("res://scripts/world/parking_access.gd")
const LegacyLayout=preload("res://tests/parking_legacy_layout.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const PPM:=20.0
var failures:=0
var crashes:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail]);if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func world_point(prop:Dictionary,v:Vector2)->Vector2:
	return Access.v(prop.p)+v.rotated(float(prop.angle))
func clear_point(world:Node,car:VehicleController2D,point:Vector2)->bool:
	var query:=PhysicsPointQueryParameters2D.new()
	query.position=point*PPM;query.collision_mask=1;query.exclude=[car.get_rid()]
	for hit in world.get_world_2d().direct_space_state.intersect_point(query,32):
		if hit.collider is StaticBody2D:return false
	return true
func drive(game:Node,world:Node,car:VehicleController2D,points:Array,label:String,baseline:bool)->Dictionary:
	var route:=PackedVector2Array()
	var length:=0.0
	for p in points:
		var px:=Vector2(p)*PPM
		if not route.is_empty():length+=px.distance_to(route[-1])/PPM
		route.append(px)
	Grid.teleport(car,Grid.pose(Vector2(points[0]),(Vector2(points[1])-Vector2(points[0])).normalized()))
	car.set_physics_process(true);world.stream_at(car.global_position);await frames(15)
	var driver:Node=Driver.new()
	driver.reaction_seconds=0;driver.throttle_limit=.28;driver.pace=.68;driver.cruise_speed_mps=10.0
	game.add_child(driver);driver.setup(car,route)
	if "prop-shop-parking-0017" in label:
		driver.pursuit_mode=true;driver.cruise_speed_mps=5.0;driver.throttle_limit=.16
	driver.launch()
	var before_crashes:=crashes;var offroad:=0;var lower_grip:=0;var min_grip:=1.0
	var distance:=0.0;var previous:=car.global_position
	var completed:=false;var samples:=0;var turns:=0.0;var prev_angle:=car.global_rotation
	for frame in maxi(1800,ceili(length/(1.6 if "prop-shop-parking-0017" in label else 3.0)*120)):
		await physics_frame
		var surface:Dictionary=world.surface_at(car.global_position);samples+=1
		min_grip=minf(min_grip,float(surface.grip))
		if str(surface.name)!="ASPHALT":offroad+=1
		if float(surface.grip)<.999:lower_grip+=1
		distance+=car.global_position.distance_to(previous)/PPM;previous=car.global_position
		turns+=absf(rad_to_deg(wrapf(car.global_rotation-prev_angle,-PI,PI)));prev_angle=car.global_rotation
		if distance>=length*.85 and car.global_position.distance_to(route[-1])<(3.1 if "prop-shop-parking-0017" in label else 1.8)*PPM:
			completed=true;break
		if crashes>before_crashes:break
	driver.stop();driver.queue_free();car.set_physics_process(false)
	var result={"completed":completed,"end":car.global_position/PPM,"target":route[-1]/PPM,"distance_m":distance,
		"planned_m":length,"offroad_frames":offroad,"lower_grip_frames":lower_grip,"minimum_grip":min_grip,
		"samples":samples,"contacts":crashes-before_crashes,"turn_deg":turns}
	if baseline:print("BASELINE DRIVE ",label," ",JSON.stringify(result))
	else:check(label,completed and offroad==0 and crashes==before_crashes and distance>=length*.85,result)
	return result
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	var baseline:bool="--baseline" in OS.get_cmdline_user_args()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var active:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.MANIFEST))
	if descriptor!=active or Pub.current().id!="haven-reach.world.json":
		printerr("FAIL exact published Haven required");quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(20)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(_a:float,_b:Vector2,_c:Vector2,_d:Vector2):crashes+=1)
	var lots:Dictionary={};var connected:=0;var good_throats:=0;var blocked:Array=[];var verified_cells:Dictionary={};var shape_hits:=0
	for prop in world.data.props:
		if str(prop.kind)!="lot":continue
		var id:=str(prop.get("authoring_id",""));lots[id]=prop
		var access:Dictionary=prop.get("road_access",{})
		if access.is_empty():
			print("LOT DISCONNECTED ",id," ",prop.p);continue
		connected+=1
		var entry:=Access.v(access.entry);var road:=Access.v(access.road)
		var inward:Vector2=-Access.v(access.outward);var tangent:=inward.orthogonal()
		var outside:=world_point(prop,road);car.global_position=outside*PPM;world.stream_at(car.global_position)
		var cells:Dictionary={}
		for local_point in [road,(road+entry)*.5,entry+inward]:
			for offset in [-1.3,0.0,1.3]:
				var pos:=world_point(prop,Vector2(local_point)+tangent*float(offset))
				cells[Vector2i((pos/float(world.chunk_m)).floor())]=true
		for cell in cells:
			if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(5)
		# Explicitly verify loaded and collision-active chunks. A point query
		# with no hits is meaningful only after actual shape registration.
		var bodies_ready:=true
		for cell in cells:
			var chunk:Node=world.chunks.get(cell)
			if not is_instance_valid(chunk) or not chunk.stream_active:bodies_ready=false;continue
			if verified_cells.has(cell):continue
			verified_cells[cell]=true
			if is_instance_valid(chunk.collider_body):
				var body:StaticBody2D=chunk.collider_body
				var positive:=false;var eligible:=0
				for child in body.get_children():
					if not child is CollisionShape2D or child.disabled:continue
					eligible+=1
					var hits:Array[Dictionary]=[]
					if child.shape is SegmentShape2D:
						# Thin wall segments have no filled interior. Probe the actual
						# midpoint across their normal instead of querying node origin.
						var a:Vector2=child.to_global(child.shape.a);var b:Vector2=child.to_global(child.shape.b)
						var mid:Vector2=(a+b)*.5;var normal:Vector2=(b-a).normalized().orthogonal()*PPM*.1
						var ray:=PhysicsRayQueryParameters2D.create(mid-normal,mid+normal,1,[car.get_rid()])
						var hit:Dictionary=world.get_world_2d().direct_space_state.intersect_ray(ray)
						if not hit.is_empty():hits.append(hit)
					else:
						var query:=PhysicsPointQueryParameters2D.new();query.position=child.global_position;query.collision_mask=1
						hits=world.get_world_2d().direct_space_state.intersect_point(query,32)
					if hits.any(func(hit):return hit.collider==body and body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))==child):positive=true;break
				if positive:shape_hits+=1
				elif eligible>0:bodies_ready=false
		if not bodies_ready:check("lot_chunks_collision_active_"+id,false,cells.keys())
		var fully_paved:=true;var unblocked:=true;var samples:=0;var first_bad:Dictionary={}
		for i in maxi(1,ceili(road.distance_to(entry)+1.0))+1:
			var local:=road.lerp(entry+inward*1.0,float(i)/maxi(1,ceili(road.distance_to(entry)+1.0)))
			for offset in [-1.3,0.0,1.3]:
				var at:=world_point(prop,local+tangent*float(offset))
				var surface:Dictionary=world.surface_at(at*PPM)
				if first_bad.is_empty() and (surface.name!="ASPHALT" or float(surface.grip)<.999):first_bad={"local":local,"offset":offset,"world":at,"surface":surface,"polygon":Access.polygon(prop),"inside":Access.contains_pavement(prop,local+tangent*float(offset)),"lot_inside":Access.lot_contains(prop,local+tangent*float(offset)),"i":i}
				fully_paved=fully_paved and surface.name=="ASPHALT" and float(surface.grip)>=.999
				unblocked=unblocked and clear_point(world,car,at);samples+=1
		if fully_paved and unblocked:good_throats+=1
		else:blocked.append([id,fully_paved,unblocked,samples,access.get("road_id",-1),first_bad])
	print("LOT RESULTS ",lots.size()," connected=",connected," full_grip_clear=",good_throats," problems=",blocked.slice(0,5))
	if not baseline:
		var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.current().source))
		var source_lots:Array=source.props.filter(func(p):return str(p.type)=="parking")
		check("all_authored_lots_have_a_native_entrance",source_lots.size()>=61 and lots.size()==source_lots.size() and connected==lots.size(),[source_lots.size(),lots.size(),connected])
		var historical:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/source-ced8f632375d8c385318.world.json"))
		var original_ids:Dictionary={}
		for prop in historical.props:
			if str(prop.type)=="parking":original_ids[str(prop.id)]=true
		var shared_stalls:=0
		var total_stalls:=0;var old_stalls:=0;var too_small:Array=[];var new_lot_ids:Array=[];var lost_bays:Array=[];var prior_bay_count:=0
		for prop in lots.values():
			var bays:Array[Dictionary]=Access.stall_layout(prop)
			total_stalls+=bays.size()
			for previous in LegacyLayout.stall_layout(prop):
				prior_bay_count+=1
				if not bays.any(func(bay):return bay.row==previous.row and bay.column==previous.column and bay.corners==previous.corners):lost_bays.append([prop.authoring_id,previous.row,previous.column])
			if original_ids.has(str(prop.authoring_id)):old_stalls+=bays.size()
			else:new_lot_ids.append(str(prop.authoring_id))
			if bays.size()<2:too_small.append([prop.authoring_id,bays.size()])
		check("all_previous_exact_grid_bay_coordinates_retained",lost_bays.is_empty() and prior_bay_count>=381,[prior_bay_count,lost_bays])
		check("every_lot_has_two_or_more_real_stalls",too_small.is_empty(),too_small)
		check("all_61_original_lots_with_441_expanded_native_stalls",original_ids.size()==61 and original_ids.keys().all(func(id):return lots.has(id)) and old_stalls==441 and total_stalls==1279,[old_stalls,total_stalls])
		check("new_lots_are_explicit_shop_parking",new_lot_ids.size()==24 and new_lot_ids.all(func(id):return id.begins_with("prop-shop-parking-")),[new_lot_ids,total_stalls-old_stalls])
		for p in source_lots:
			if not str(p.id).begins_with("prop-access-parking-") or "driveway" in str(p.name).to_lower():continue
			var actual:Dictionary=lots.get(str(p.id),{})
			if not actual.is_empty() and not Access.stall_layout(actual).is_empty():shared_stalls+=1
		check("authored_shared_lots_have_real_complete_stalls",shared_stalls>=23,shared_stalls)
		check("all_lot_throats_have_full_grip_and_no_solid_obstruction",good_throats==lots.size(),blocked)
		check("actual_loaded_collision_positive_controls",verified_cells.size()>10 and shape_hits>10,[verified_cells.size(),shape_hits])
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var planner:RefCounted=hud.waypoints.planner
	var nav:RefCounted=planner.network
	var cases:Array=[
		{"id":"prop-hr-0233","road":Vector2(744.062,950),"via":Vector2(740,1008.5),"center":Vector2(740,1025),"from":Vector2(700,953),"car":"acura-integra","expected_road":61},
		{"id":"prop-hr-0309","road":Vector2(900,1250),"via":Vector2(900,1191.5),"center":Vector2(900,1175),"from":Vector2(940,1247),"car":"ford-f150","expected_road":62}
	]
	for item in cases:
		var prop:Dictionary=lots.get(item.id,{})
		if not check("legacy_shared_lot_exists_"+item.id,not prop.is_empty()):continue
		if not check("real_vehicle_loaded_"+item.car,Catalog.select(car,Catalog.find_by_id(item.car))):continue
		car.external_input=true
		var planned:Dictionary=planner.plan_waypoint(item.from,item.center,Vector2.ZERO)
		var road_ids:Array=[]
		for edge in planned.get("edges",[]):road_ids.append(int(nav.edges[edge].road))
		print("GRAPH ROUTE ",item.id," ",road_ids," access=",planned.get("access_distance_m",-1)," end=",planned.get("road_destination_m",-1))
		if not baseline:check("legal_graph_uses_service_road_"+item.id,road_ids.has(int(item.expected_road)) and float(planned.get("access_distance_m",INF))<20.0,[road_ids,planned.get("access_distance_m",INF)])
		var access:Dictionary=prop.get("road_access",{})
		if not baseline:
			check("shared_lot_access_uses_expected_service_road_"+item.id,int(access.get("road_id",-1))==int(item.expected_road),access)
		var inward:Vector2=(item.via-item.road).normalized()
		var points:Array=[item.from,item.road-(item.road-item.from).normalized()*11,item.road+inward*11,item.via,item.center]
		if not access.is_empty():
			var actual_road:=world_point(prop,Access.v(access.road))
			var actual_entry:=world_point(prop,Access.v(access.entry))
			points=[item.from,item.road-(item.road-item.from).normalized()*11,item.road+inward*11,actual_road,actual_entry,item.center]
		await drive(game,world,car,points,item.car+"_actual_ingress",baseline)
		points.reverse()
		await drive(game,world,car,points,item.car+"_actual_egress",baseline)
	if not baseline:
		for new_case in [{"center":Vector2(565.4,875),"vehicle":"acura-integra","label":"new_shared_lot"},{"center":Vector2(377.525,1117.4),"vehicle":"ford-f150","label":"private_driveway"}]:
			var selected:Dictionary={};var gap:=INF
			for prop in lots.values():
				if not str(prop.authoring_id).begins_with("prop-access-parking-"):continue
				var d:=Access.v(prop.p).distance_to(new_case.center)
				if d<gap:gap=d;selected=prop
			if not check(new_case.label+"_exists",not selected.is_empty() and gap<3.0,gap):continue
			var access:Dictionary=selected.get("road_access",{})
			if not check(new_case.label+"_has_access",not access.is_empty(),access):continue
			if not check(new_case.label+"_vehicle_loaded",Catalog.select(car,Catalog.find_by_id(new_case.vehicle))):continue
			car.external_input=true
			var road:=world_point(selected,Access.v(access.road));var entry:=world_point(selected,Access.v(access.entry))
			var center:=Access.v(selected.p);var normal:Vector2=(entry-road).normalized()
			var tangent:=normal.orthogonal()
			var pts:Array=[road-tangent*12, road-tangent*5,road+normal*5,entry,center]
			await drive(game,world,car,pts,new_case.label+"_actual_ingress",false)
			pts.reverse();await drive(game,world,car,pts,new_case.label+"_actual_egress",false)
		var shops:Array=lots.values().filter(func(p):return str(p.authoring_id).begins_with("prop-shop-parking-"))
		if not shops.is_empty():
			var selected_pairs:Array=[{"id":"prop-shop-parking-0001","vehicle":"acura-integra"},{"id":"prop-shop-parking-0027","vehicle":"ford-f150"},{"id":"prop-shop-parking-0017","vehicle":"acura-integra"}]
			for item in selected_pairs:
				var prop:Dictionary=lots.get(item.id,{})
				if not check("new_shop_lot_exists_"+str(item.id),not prop.is_empty()):continue
				var access:Dictionary=prop.get("road_access",{})
				if not check("new_shop_vehicle_loaded_"+str(item.vehicle),Catalog.select(car,Catalog.find_by_id(str(item.vehicle)))):continue
				if not check("new_shop_actual_access_"+str(prop.authoring_id),not access.is_empty()):continue
				car.external_input=true
				var road:=world_point(prop,Access.v(access.road));var entry:=world_point(prop,Access.v(access.entry))
				var center:=Access.v(prop.p);var normal:Vector2=(entry-road).normalized();var tangent:=normal.orthogonal()
				# Choose the clear real approach direction on its surface road.
				car.global_position=road*PPM;world.stream_at(car.global_position);await frames(8)
				var direction:=1.0
				if str(world.surface_at((road-tangent*12)*PPM).name)!="ASPHALT" or not clear_point(world,car,road-tangent*12):direction=-1.0
				var pts:Array=[road-tangent*12*direction,road-tangent*5*direction,road+normal*5,entry,center]
				if str(prop.authoring_id)=="prop-shop-parking-0017":
					check("marina_hotel_uses_new_dedicated_driveway",int(access.road_id)==71,access)
					var plan:Dictionary=planner.plan_waypoint(Vector2(515,1250),center,Vector2.ZERO,0,0,10)
					var used:Array=[]
					for edge in plan.get("edges",[]):used.append(int(nav.edges[edge].road))
					check("marina_hotel_legal_access_route_uses_new_driveway",used.has(10) and used.has(71),used)
					pts=[Vector2(515,1250),Vector2(529,1250),Vector2(533,1251.5),Vector2(535,1255),Vector2(535,1294),Vector2(533.5,1299),road+normal*5,entry,center]
				await drive(game,world,car,pts,"shop_"+str(prop.authoring_id)+"_actual_ingress",false)
				pts.reverse();await drive(game,world,car,pts,"shop_"+str(prop.authoring_id)+"_actual_egress",false)
		for alley in [{"road":67,"a":Vector2(820,865),"b":Vector2(980,910),"aroad":3,"broad":4},{"road":68,"a":Vector2(710,1100),"b":Vector2(710,1250),"aroad":9,"broad":10}]:
			for reverse in [false,true]:
				var a:Vector2=alley.b if reverse else alley.a;var b:Vector2=alley.a if reverse else alley.b
				var ar:int=alley.broad if reverse else alley.aroad;var br:int=alley.aroad if reverse else alley.broad
				var plan:Dictionary=planner.plan_waypoint(a,b,Vector2.ZERO,0,0,ar,br)
				var used:Array=[]
				for edge in plan.get("edges",[]):used.append(int(nav.edges[edge].road))
				check("legal_shortest_through_alley_%d_%s"%[alley.road,reverse],used.has(alley.road) and used.has(ar) and used.has(br) and float(plan.get("access_distance_m",INF))<10,{"roads":used,"length_m":plan.get("length_m",INF)})
	check("active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN SHARED PARKING: ","BASELINE MEASURED" if baseline else ("PASS" if failures==0 else "FAIL"))
	game.queue_free();await frames(3);quit(1 if failures>0 else 0)
