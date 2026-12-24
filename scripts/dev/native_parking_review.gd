extends RefCounted
## Editor advisory using the runtime parking throat geometry. Does not add
## roads, register traffic lanes or certify clearance from scenery.
const Access=preload("res://scripts/world/parking_access.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")

static func road_paths(roads: Array) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	for road in roads:
		if not Access.road_can_connect(road):continue
		var line:=Session.road_path(road)
		if line.size()<2:continue
		var bounds:=Rect2(line[0],Vector2.ZERO)
		for point in line:bounds=bounds.expand(point)
		result.append({"id":str(road.id),"name":str(road.get("name",road.id)),"line":line,"width":float(road.get("width",10.0)),"bounds":bounds})
	return result

static func lot_instance(prop: Dictionary) -> Dictionary:
	var size:=Session.prop_base_size_m(prop)*float(prop.get("scale",1))*Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
	return {"p":[float(prop.x),float(prop.y)],"size":[size.x,size.y],"angle":deg_to_rad(float(prop.get("rotation",0))),"parking_outline":prop.get("parkingOutline",[]),"entrance_width":float(prop.get("entranceWidth",8)),"stall_width":float(prop.get("stallWidth",3.0)),"stall_direction":str(prop.get("stallDirection","auto"))}

## Source-local conservative visual footprints. Runtime independently uses
## exact baked chunk indices. Explicit noncollidable decor does not block.
static func source_solids(lot:Dictionary,props:Array)->Array:
	var result:Array=[]
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M+10.0
	for prop in props:
		if bool(prop.get("hidden",false)) or prop.get("collisionEnabled",true)==false:continue
		if str(prop.get("type",""))=="guardrail" and 0 not in prop.get("guardrailLayers",[0]):continue
		var solid:=str(prop.get("type","")) in ["house","building","warehouse","garage","gas_station","barrier","decorative_vehicle","parked_car","rock","boulder","island","guardrail"] or str(prop.get("assetCollision",""))=="solid" or bool(prop.get("collisionEnabled",false))
		if not solid:continue
		var pos:=Vector2(float(prop.x),float(prop.y))
		var size:=Session.prop_base_size_m(prop)*float(prop.get("scale",1))*Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
		if center.distance_to(pos)>radius+size.length()*.5:continue
		var angle:=deg_to_rad(float(prop.get("rotation",0)))
		if prop.has("assetPath"):
			var source:Dictionary={"kind":str(prop.get("type","")),"asset_path":str(prop.assetPath),"asset_region":prop.get("assetRegion",[])}
			result.append(Access.building_blocker(lot,source,pos,size,angle))
		else:result.append(Access.blocker_box(lot,pos,size+Vector2.ONE*.3,angle))
	return result

static func source_road_blockers(lot:Dictionary,roads:Array[Dictionary])->Array:
	var result:Array=[]
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+2.0
	for road in roads:
		var width:=float(road.width)+.3
		if road.has("bounds") and not Rect2(road.bounds).grow(radius+width*.5).has_point(center):continue
		var line:PackedVector2Array=road.line
		for i in range(1,line.size()):
			var a:=line[i-1]
			var b:=line[i]
			var delta:=b-a
			if delta.length()<.01 or center.distance_to(Geometry2D.get_closest_point_to_segment(center,a,b))>radius+width*.5:continue
			result.append(Access.blocker_box(lot,(a+b)*.5,Vector2(delta.length()+.3,width),delta.angle()))
	return result

static func review(lot: Dictionary, roads: Array[Dictionary],props:Array=[]) -> Dictionary:
	var center:=Access.v(lot.p)
	var radius:=minf(256.0,Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M)
	var candidates: Array[Dictionary]=[]
	for road in roads:
		# Every eligible segment must fall inside the lot's search radius.
		# Conservative AABB expansion skips only mathematically impossible
		# candidates, including during continuous road-point previews.
		if road.has("bounds") and not Rect2(road.bounds).grow(radius+.001).has_point(center):continue
		var best: Dictionary={}
		var line: PackedVector2Array=road.line
		for i in range(1,line.size()):
			var p:=Geometry2D.get_closest_point_to_segment(center,line[i-1],line[i])
			var distance:=center.distance_to(p)
			if distance>radius or (not best.is_empty() and distance>=float(best.distance)):continue
			var access:=Access.access_for(lot,p*Access.PPM)
			if access.is_empty():continue
			best={"road":road,"point":p,"distance":distance,"access":access}
		if not best.is_empty():candidates.append(best)
	if candidates.is_empty():
		return {"status":"unattached","text":"No valid ground-road entrance within 26 m of the lot edge. Move the lot closer or draw a connecting street."}
	candidates.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return str(a.road.id)<str(b.road.id) if is_equal_approx(float(a.distance),float(b.distance)) else float(a.distance)<float(b.distance))
	var first: Dictionary=candidates[0]
	var road: Dictionary=first.road
	var line: PackedVector2Array=road.line
	var access: Dictionary=first.access
	var point: Vector2=first.point
	var near_end:=line[0].distance_to(line[-1])>.1 and (point.distance_to(line[0])<4.0 or point.distance_to(line[-1])<4.0)
	var ambiguous:=candidates.size()>1 and float(candidates[1].distance)-float(first.distance)<3.0
	var overlap:=Access.lot_contains(lot,Access.v(access.road))
	var cautions: PackedStringArray=[]
	if ambiguous:cautions.append("another road also fits nearby")
	if near_end:cautions.append("near a road end; check the join")
	if overlap:cautions.append("road centerline crosses the lot")
	var instance:=lot.duplicate(true)
	instance.road_access=access
	var blockers:=source_solids(lot,props)
	var throat:=Access.polygon(instance)
	for obstacle in blockers:
		if not Geometry2D.intersect_polygons(throat,obstacle).is_empty():
			cautions.append("solid scenery overlaps the entrance");break
	instance.stall_blockers=blockers+source_road_blockers(lot,roads)
	var count:=Access.stall_layout(instance).size()
	if count==0:cautions.append("no full-size clear stall and aisle fit")
	var status: String="review" if not cautions.is_empty() else "candidate"
	var text: String="%s: %s · %.1f m to road centerline."%["Review entrance" if status=="review" else "Entrance preview",road.name,float(access.gap_m)]
	if not cautions.is_empty():text+=" "+ "; ".join(cautions).capitalize()+"."
	text+=" %d full-size clear bays. Check driving clearance in Test Drive."%count
	var polygon:=PackedVector2Array()
	for p in Access.polygon(instance):
		polygon.append((center+p.rotated(float(lot.angle)))*Access.PPM)
	return {"status":status,"text":text,"access":access,"polygon":polygon,"road_id":road.id,"center":center*Access.PPM,"stall_blockers":instance.stall_blockers}
