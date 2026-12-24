extends "res://tests/crown_harbor_drive_test.gd"
## Independent immutable V2 city's curved roads and commercial parcel.
## Drive controls only after each legitimate starting pose.
const Precise=preload("res://tests/helpers/native_precise_route_driver.gd")
const Prior="res://worlds/published/source-a630942de573322b7b1c.world.json"
func compiled_road(name:String)->int:
	for i in world.data.roads.size():
		if str(world.data.roads[i].name)==name:return i
	return -1
func actual_prop(id:String)->Dictionary:
	for p in world.data.props:
		if str(p.get("authoring_id",""))==id:return p
	return {}
func native_city_geometry()->void:
	var prior:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Prior))
	var before:Dictionary={}
	for r in prior.roads:before[str(r.id)]=r
	var old_ok:=true;var curved:=0;var added:=0;var connected:=0;var total:=0.0;var missing:Array=[]
	for r in source.roads:
		if before.has(str(r.id)):
			old_ok=old_ok and before[str(r.id)]==r;continue
		if str(r.name).begins_with("Crown Harbor Ring"):continue
		added+=1;var id:=compiled_road(str(r.name))
		if id<0:missing.append(r.name);continue
		var road:Dictionary=world.data.roads[id];var path:=road_path(id);var deviation:=0.0;var length:=0.0;var turn:=0.0
		for i in range(1,path.size()):
			length+=path[i-1].distance_to(path[i]);deviation=maxf(deviation,path[i].distance_to(Geometry2D.get_closest_point_to_segment(path[i],path[0],path[-1])))
			if i>=2:turn+=absf(rad_to_deg(wrapf((path[i]-path[i-1]).angle()-(path[i-1]-path[i-2]).angle(),-PI,PI)))
		total+=length
		if deviation>2.0 and turn>12.0:curved+=1
		var mouths:Dictionary={}
		for i in world.data.junctions.size():
			var j:Dictionary=world.data.junctions[i]
			if j.roads.any(func(raw):return int(raw)==id) and j.roads.size()>1 and (v(j.p).distance_to(path[0])<2 or v(j.p).distance_to(path[-1])<2):mouths[i]={"in":0,"out":0}
		for e in graph.edges:
			if bool(e.connector):continue
			for raw in e.next:
				var nxt:Dictionary=graph.edges[int(raw)]
				if bool(nxt.connector) and nxt.next.size()==1:nxt=graph.edges[int(nxt.next[0])]
				if int(e.road)!=id and int(nxt.road)==id and mouths.has(int(nxt.start_j)):mouths[int(nxt.start_j)].in+=1
				if int(e.road)==id and int(nxt.road)!=id and mouths.has(int(e.end_j)):mouths[int(e.end_j)].out+=1
		var okay:bool=mouths.size()>=2 and mouths.values().all(func(x):return int(x.in)>0 and int(x.out)>0) and int(road.lanes)==2 and absf(float(road.width)-12)<.02
		if okay:connected+=1
		else:missing.append([r.name,mouths,road.width,road.lanes])
	check("all_original_city_road_records_preserved",old_ok and before.size()==71)
	check("new_curved_city_and_east_roads_are_real_two_way_mouths",added>=34 and connected==added and curved>=added-2 and total>6500,[added,connected,curved,total,missing])
func drive_city_curves()->void:
	for spec in [["Garden Crescent 1","acura-integra"],["Exchange Lane 5","ford-f150"],["Foundry Inner Crescent 8","acura-integra"],["Seabreeze Crescent 98","ford-f150"]]:
		var path:=full_path([[spec[0],false]])
		var row:=await physical_route("new_city_curve_"+str(spec[0]),path,str(spec[1]),["ASPHALT","CONCRETE"],true,9.0,Callable(),func():return Precise.new())
		check("actual_organic_steering_"+str(spec[0]),not row.is_empty() and bool(row.completed) and float(row.turn_deg)>12 and float(row.actual_m)>40,row)
func parcel_geometry()->Dictionary:
	var lot:=actual_prop("prop-ch-lot-market-contact");var building:=actual_prop("prop-ch-site-market-contact")
	if not check("named_commercial_property_native_lot_and_building",not lot.is_empty() and not building.is_empty()):return {}
	var tex:Texture2D=Art.project_sprite(str(building.asset_path),building.get("asset_region",[]))
	var fitted:=Fit.collision_rect(tex,v(building.size),str(building.kind),str(building.asset_path))
	var front:=v(building.p)+Vector2(fitted.get_center().x,fitted.end.y).rotated(float(building.angle))
	var toward:Vector2=Vector2.DOWN.rotated(float(building.angle));var local:Vector2=(front-v(lot.p)).rotated(-float(lot.angle))
	var outline:=Access.lot_outline(lot);var nearest:=Vector2.INF;var gap:=INF
	for i in outline.size():
		var near:=Geometry2D.get_closest_point_to_segment(local,outline[i],outline[(i+1)%outline.size()])
		if near.distance_to(local)<gap:gap=near.distance_to(local);nearest=near
	var edge:=world_point(lot,nearest);var face_ok:bool=(edge-front).normalized().dot(toward)>.99
	await load_at(v(lot.p))
	var paved:=true;var clear:=true
	for t in [.2,.5,.8]:
		var at:=front.lerp(edge,t);paved=paved and str(world.surface_at(at*PPM).name)=="ASPHALT";clear=clear and clear_point(at)
	check("actual_named_facade_faces_attached_paved_lot",gap>=.6 and gap<=1.2 and face_ok and paved and clear,[front,edge,gap,face_ok,paved,clear])
	return lot
func make_park_driver()->Node:
	var result:=Precise.new();result.park_stop=true;return result
func park_vehicle(lot:Dictionary,id:String)->void:
	var access:Dictionary=lot.get("road_access",{})
	if not check("real_named_lot_entrance_"+id,not access.is_empty(),access):return
	if not check("real_vehicle_config_"+id,Catalog.select(car,Catalog.find_by_id(id))):return
	var display:Vector2=Catalog.display_size_px(Catalog.find_by_id(id))/PPM
	var road:=world_point(lot,v(access.road));var entry:=world_point(lot,v(access.entry));var inward:Vector2=(entry-road).normalized()
	var best:Dictionary={};var score:=INF
	for bay in Access.stall_layout(lot):
		var corners:PackedVector2Array=bay.corners
		if corners[0].distance_to(corners[1])<display.y+.1 or corners[1].distance_to(corners[2])<display.x+.1:continue
		var opened:=world_point(lot,Vector2(bay.open));var head:=world_point(lot,Vector2(bay.head));var center:Vector2=(opened+head)*.5
		var toward:Vector2=(head-opened).normalized();var approach:=opened-toward*3.2
		var progression:float=(approach-entry).dot(inward)
		if progression<6.0:continue
		if str(lot.get("stall_direction",""))=="vertical" and toward.dot(inward)<.95:continue
		var cost:float=absf((approach-entry).dot(inward.orthogonal()))+absf(progression-12.0)*.25
		if cost<score:score=cost;best={"center":center,"open":opened,"head":head,"toward":toward,"approach":approach,"bay":bay}
	if not check("marked_stall_fits_actual_body_"+id,not best.is_empty(),display):return
	var center:Vector2=best.center;var approach:Vector2=best.approach;var toward:Vector2=best.toward
	# A marked central aisle provides a curved approach into the selected
	# stall. These are steering destinations, never coordinate writes.
	var start:=road-inward*1.5;var before_turn:=approach-inward*4.5;var near_turn:=approach-inward*1.6
	var route:=PackedVector2Array([start,road,entry,before_turn,near_turn,approach+toward*1.0,Vector2(best.open),center])
	if toward.dot(inward)>.95:
		# Perimeter-aligned vertical bays: enter through the reserved throat,
		# take a smooth lane shift in the central aisle, then enter straight.
		var begin_shift:=entry+inward*2.6;var end_shift:Vector2=Vector2(best.open)-toward*5.0
		var span:=maxf(4.0,(end_shift-begin_shift).dot(inward))
		var first_control:=begin_shift+inward*span*.54;var second_control:=end_shift-toward*span*.54
		route=PackedVector2Array([start,road,entry,begin_shift])
		for i in range(1,15):
			var t:=float(i)/14.0;var u:=1.0-t
			route.append(begin_shift*u*u*u+first_control*3*u*u*t+second_control*3*u*t*t+end_shift*t*t*t)
		route.append(Vector2(best.open));route.append(center)
	elif id=="ford-f150":
		# A longer pickup makes a wide physical turn before entering the bay.
		var radius:=7.2;var end_turn:Vector2=Vector2(best.open)-toward*5.0
		var begin_turn:=end_turn-toward*radius-inward*radius
		var control1:=begin_turn+inward*radius*.5523;var control2:=end_turn-toward*radius*.5523
		route=PackedVector2Array([start,road,entry,begin_turn])
		for i in range(1,13):
			var t:=float(i)/12.0;var u:=1.0-t
			route.append(begin_turn*u*u*u+control1*3*u*u*t+control2*3*u*t*t+end_turn*t*t*t)
		route.append(Vector2(best.open));route.append(center)
	print("PARK MANEUVER ",id," ",route)
	var row:=await physical_route("actual_commercial_lot_ingress_and_park_"+id,route,id,["ASPHALT","CONCRETE"],true,3.8,Callable(),make_park_driver,.14)
	var pose_error:=car.global_position.distance_to(center*PPM)/PPM;var heading_error:=absf(rad_to_deg(wrapf(Vector2.UP.rotated(car.rotation).angle()-toward.angle(),-PI,PI)))
	var all_inside:=true;var polygon:PackedVector2Array=best.bay.corners
	for local in [-display*.5,Vector2(display.x*.5,-display.y*.5),display*.5,Vector2(-display.x*.5,display.y*.5)]:
		var corner:Vector2=(car.global_position/PPM+Vector2(local).rotated(car.rotation)-v(lot.p)).rotated(-float(lot.angle))
		all_inside=all_inside and Geometry2D.is_point_in_polygon(corner,polygon)
	check("actual_stopped_vehicle_inside_marked_bay_"+id,not row.is_empty() and bool(row.completed) and pose_error<1.1 and heading_error<20 and all_inside and car.linear_velocity.length()<.6,[pose_error,heading_error,all_inside,car.linear_velocity.length(),display,center,car.global_position/PPM])
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("exact_crown_catalog_candidate",not candidate.is_empty()):finish();return
	# V3 intentionally replaces several east roads. Preserve the earlier full V2
	# real-driving regression against its immutable published package.
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json"))
	descriptor.archive="res://worlds/published/world-abb4f54d0225dae55be7.world.json"
	descriptor.source="res://worlds/published/source-abb4f54d0225dae55be7.world.json"
	descriptor.source_sha256="386c6d65cf6a3ce82f0733c44fddc1650135098becc225d38c37baa5004f8f0e"
	if not check("immutable_v2_history_exact",FileAccess.get_sha256(descriptor.archive)=="abb4f54d0225dae55be784808ece974816804b491fbeaf42967fa724fcf59062" and FileAccess.get_sha256(descriptor.source)==descriptor.source_sha256):finish();return
	original[descriptor.archive]=signature(descriptor.archive);original[descriptor.source]=signature(descriptor.source)
	candidate=Publication.resolve_manifest(descriptor)
	if not check("retained_v2_package_resolves",not candidate.is_empty()):finish();return
	source=JSON.parse_string(FileAccess.get_file_as_string(candidate.source))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("real_published_game_scene",world.initialization_complete and is_instance_valid(car)):finish();return
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,_velocity:Vector2):
		crashes+=1;last_contact={"point_m":point/PPM,"normal":normal,"speed_mps":speed,"car_layer":car.road_layer})
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	native_city_geometry()
	if not "--parking-only" in OS.get_cmdline_user_args():await drive_city_curves()
	var lot:=await parcel_geometry()
	if not lot.is_empty():
		for id in ["acura-integra","ford-f150"]:await park_vehicle(lot,id)
	check("bounded_city_streaming_no_failed_chunks",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.failed_chunks])
	check("immutable_catalog_and_play_selector_preserved",original.keys().all(func(path):return signature(path)==original[path]))
	game.queue_free();await frames(3);game=null
	print("CROWN HARBOR CITY AND PARKING: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
