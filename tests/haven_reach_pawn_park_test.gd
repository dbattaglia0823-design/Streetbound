extends "res://tests/haven_reach_parking_test.gd"
## Real published candidate, native physics and original park preservation.
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Art=preload("res://scripts/world/coast_art.gd")
const BASELINE_SOURCE="res://worlds/published/source-cf1b9c5595966991bbe7.world.json"
func v2(a:Array)->Vector2:return Vector2(float(a[0]),float(a[1]))
func footprint(p:Dictionary)->PackedVector2Array:
	var shape:=Rect2(-v2(p.size)*.5,v2(p.size))
	if str(p.kind)=="building":
		shape=Fit.collision_rect(Art.project_sprite(str(p.asset_path),p.get("asset_region",[])),v2(p.size),str(p.kind),str(p.asset_path))
	var pts:=PackedVector2Array()
	for q in [shape.position,Vector2(shape.end.x,shape.position.y),shape.end,Vector2(shape.position.x,shape.end.y)]:pts.append(world_point(p,q))
	return pts
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var candidate:=Pub.resolve_manifest(descriptor)
	if not bool(candidate.get("published",false)) or candidate.id!="haven-reach.world.json":quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(candidate.source))
	var old:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(BASELINE_SOURCE))
	var old_park:Array=old.regions.filter(func(x):return "park" in str(x.id))
	var new_park:Array=source.regions.filter(func(x):return "park" in str(x.id))
	check("original_park_regions_and_walk_layouts_unchanged",old_park==new_park)
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(20)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(_a:float,_b:Vector2,_c:Vector2,_d:Vector2):crashes+=1)
	var props:Dictionary={}
	for prop in world.data.props:props[str(prop.get("authoring_id",""))]=prop
	var shop:Dictionary=props.get("prop-hr-0022",{})
	var lot:Dictionary=props.get("prop-shop-parking-0022",{})
	var link:Dictionary=props.get("prop-shop-walk-0022",{})
	if not check("original_pawn_shop_lot_and_link_exist",not shop.is_empty() and not lot.is_empty() and not link.is_empty()):quit(1);return
	var overlaps:Array=[]
	for region in old_park.filter(func(x):return str(x.id).begins_with("region-park-")):
		var polygon:=PackedVector2Array()
		for p in region.points:polygon.append(Vector2(float(p.x),float(p.y)))
		for prop in [shop,lot,link]:
			if not Geometry2D.intersect_polygons(footprint(prop),polygon).is_empty():overlaps.append([prop.authoring_id,region.id])
	check("actual_native_shop_lot_and_link_clear_every_original_park",overlaps.is_empty(),overlaps)
	check("all_85_real_native_lots_preserved",world.data.props.filter(func(p):return str(p.kind)=="lot").size()==85)
	var access:Dictionary=lot.get("road_access",{})
	if not check("native_pawn_lot_has_clear_road_access_and_real_bays",not access.is_empty() and Access.stall_layout(lot).size()>=2,[access,Access.stall_layout(lot).size()]):quit(1);return
	var road:=world_point(lot,Access.v(access.road));var entry:=world_point(lot,Access.v(access.entry));var center:=Access.v(lot.p)
	var normal:Vector2=(entry-road).normalized();var tangent:=normal.orthogonal()
	car.global_position=road*PPM;world.stream_at(car.global_position);await frames(15)
	var clear:=true
	for i in maxi(1,ceili(road.distance_to(entry)+2))+1:
		var p:=road.lerp(entry+normal*2,float(i)/maxi(1,ceili(road.distance_to(entry)+2)))
		for offset in [-1.3,0.0,1.3]:
			var at:=p+tangent*float(offset);var surf:Dictionary=world.surface_at(at*PPM)
			clear=clear and str(surf.name)=="ASPHALT" and float(surf.grip)>=.999 and clear_point(world,car,at)
	check("native_pawn_parking_throat_is_full_grip_and_physically_clear",clear,[road,entry,center])
	# Ask the actual route driver to enter and leave, not merely a point query.
	for vehicle_id in ["acura-integra","ford-f150"]:
		check("vehicle_loaded_"+vehicle_id,Catalog.select(car,Catalog.find_by_id(vehicle_id)))
		car.external_input=true
		var direction:=1.0
		if str(world.surface_at((road-tangent*12)*PPM).name)!="ASPHALT" or not clear_point(world,car,road-tangent*12):direction=-1.0
		var route:Array=[road-tangent*12*direction,road-tangent*5*direction,road+normal*5,entry,center]
		await drive(game,world,car,route,vehicle_id+"_pawn_actual_ingress",false)
		route.reverse();await drive(game,world,car,route,vehicle_id+"_pawn_actual_egress",false)
	var markers:Dictionary={}
	for item in world.data.editor_game_markers:markers[str(item.id)]=item
	var marker:Dictionary=markers.get("marker-robbery-pawn",{})
	var contact:Dictionary=markers.get("marker-campaign-robbery-contact",{})
	if not check("pawn_target_and_original_contact_stable_ids",not marker.is_empty() and not contact.is_empty() and str(marker.name)=="Market Pawn Shop"):quit(1);return
	var offer:Dictionary={}
	for item in contact.properties.offers:
		if str(item.id)=="job_pawn":offer=item;break
	check("original_pawn_offer_target_link",Rules.robbery_target_ids(offer)==["marker-robbery-pawn"] and str(offer.robbery_tier)=="pawn")
	var marker_pos:=Vector2(float(marker.x),float(marker.y))
	car.global_position=marker_pos*PPM;world.stream_at(car.global_position);await frames(10)
	check("actual_pawn_marker_clear_and_near_store",marker_pos.distance_to(v2(shop.p))<100.0 and clear_point(world,car,marker_pos),[marker_pos,shop.p])
	Catalog.select(car,Catalog.find_by_id("ford-f150"));car.global_position=Vector2(float(contact.x),float(contact.y))*PPM;car.linear_velocity=Vector2.ZERO
	car.reconcile_road_contact(-1,0.0);car.reset_physics_interpolation();world.stream_at(car.global_position);await frames(10)
	game.vehicle_ownership.player_xp=100000;game.vehicle_ownership.underground_reputation=1000
	var result:Dictionary=game.driving_contracts.try_start_offer(contact,offer)
	check("actual_original_pawn_contract_starts_and_routes_to_relocated_target",str(result.get("result",""))=="started" and str(game.driving_contracts.robbery_target.get("id",""))=="marker-robbery-pawn",result)
	if str(result.get("result",""))=="started":
		car.global_position=marker_pos*PPM;car.linear_velocity=Vector2.ZERO;car.reset_physics_interpolation();world.stream_at(car.global_position);await frames(10)
		game.driving_contracts._physics_process(1.0/120.0)
		check("actual_relocated_pawn_target_opens_minigame",game.driving_contracts.stage=="minigame" and is_instance_valid(game.driving_contracts.robbery_popup),game.driving_contracts.stage)
		game.driving_contracts.abandon()
	check("testing_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN PAWN PARK: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(1 if failures else 0)
