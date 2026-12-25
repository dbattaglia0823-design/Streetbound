extends RefCounted
## Editor advisory using the runtime parking throat geometry. Does not add
## roads, register traffic lanes or certify clearance from scenery.
const Access=preload("res://scripts/world/parking_access.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Art=preload("res://scripts/world/coast_art.gd")
const Footprint=preload("res://scripts/dev/building_selection_footprint.gd")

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
const SOLID_CELL_M:=64.0

static func _solid_record(prop:Dictionary)->Dictionary:
	if bool(prop.get("hidden",false)) or prop.get("collisionEnabled",true)==false or str(prop.get("type","")) in ["decorative_vehicle","parked_car"]:return {}
	if str(prop.get("type",""))=="guardrail" and 0 not in prop.get("guardrailLayers",[0]):return {}
	var solid:=str(prop.get("type","")) in ["house","building","warehouse","garage","gas_station","barrier","rock","boulder","island","guardrail"] or str(prop.get("assetCollision",""))=="solid" or bool(prop.get("collisionEnabled",false))
	if not solid:return {}
	var pos:=Vector2(float(prop.x),float(prop.y))
	var size:=Session.prop_base_size_m(prop)*float(prop.get("scale",1))*Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
	return {"prop":prop,"pos":pos,"size":size,"radius":size.length()*.5}

static func _solid_cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/SOLID_CELL_M),floori(p.y/SOLID_CELL_M))

## One source index for a batch of parking reviews. Index the same bounding
## circles as the previous exhaustive scan; preserve source order and the
## exact narrow phase, including art fitting. Very large shapes stay in a
## separate always-considered list rather than indexing excessive cells.
static func solid_index(props:Array)->Dictionary:
	var records:Array[Dictionary]=[]
	var cells:Dictionary={}
	var wide:Array[int]=[]
	for prop in props:
		var entry:=_solid_record(prop)
		if entry.is_empty():continue
		var i:=records.size();records.append(entry)
		var lo:=_solid_cell(Vector2(entry.pos)-Vector2.ONE*(float(entry.radius)+.02))
		var hi:=_solid_cell(Vector2(entry.pos)+Vector2.ONE*(float(entry.radius)+.02))
		if (hi.x-lo.x+1)*(hi.y-lo.y+1)>64:wide.append(i);continue
		for x in range(lo.x,hi.x+1):
			for y in range(lo.y,hi.y+1):
				var key:=Vector2i(x,y)
				if not cells.has(key):cells[key]=[]
				cells[key].append(i)
	return {"records":records,"cells":cells,"wide":wide}

static func _solid_candidates(index:Dictionary,center:Vector2,radius:float)->Array:
	var lo:=_solid_cell(center-Vector2.ONE*(radius+.02))
	var hi:=_solid_cell(center+Vector2.ONE*(radius+.02))
	if (hi.x-lo.x+1)*(hi.y-lo.y+1)>256:return index.records
	var seen:Dictionary={}
	for i in index.wide:seen[i]=true
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for i in index.cells.get(Vector2i(x,y),[]):seen[i]=true
	var ids:=seen.keys();ids.sort()
	var result:Array=[]
	for i in ids:result.append(index.records[i])
	return result

static func _source_solids_exhaustive(lot:Dictionary,props:Array)->Array:
	var result:Array=[]
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M+10.0
	for prop in props:
		if bool(prop.get("hidden",false)) or prop.get("collisionEnabled",true)==false or str(prop.get("type","")) in ["decorative_vehicle","parked_car"]:continue
		if str(prop.get("type",""))=="guardrail" and 0 not in prop.get("guardrailLayers",[0]):continue
		var solid:=str(prop.get("type","")) in ["house","building","warehouse","garage","gas_station","barrier","rock","boulder","island","guardrail"] or str(prop.get("assetCollision",""))=="solid" or bool(prop.get("collisionEnabled",false))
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

## Exact nearby authored records which can change permanent bay paint.
static func solid_signature(lot:Dictionary,index:Dictionary)->Array:
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M+10.0
	var result:Array=[]
	for entry in _solid_candidates(index,center,radius):
		if center.distance_to(Vector2(entry.pos))<=radius+float(entry.radius):
			result.append(entry.prop)
	return result

static func source_solids(lot:Dictionary,props:Array,index:Dictionary={})->Array:
	var result:Array=[]
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M+10.0
	if index.is_empty():return _source_solids_exhaustive(lot,props)
	var records:=_solid_candidates(index,center,radius)
	for entry in records:
		var pos:Vector2=entry.pos
		if center.distance_to(pos)>radius+float(entry.radius):continue
		var prop:Dictionary=entry.prop
		var size:Vector2=entry.size
		var angle:=deg_to_rad(float(prop.get("rotation",0)))
		if prop.has("assetPath"):
			var source:Dictionary={"kind":str(prop.get("type","")),"asset_path":str(prop.assetPath),"asset_region":prop.get("assetRegion",[])}
			result.append(Access.building_blocker(lot,source,pos,size,angle))
		else:result.append(Access.blocker_box(lot,pos,size+Vector2.ONE*.3,angle))
	return result

## Vehicles retain collision but are NOT permanent paint blockers. Only
## selected/advisory reviews need these conservative physical footprints.
static func vehicle_blockers(lot:Dictionary,props:Array)->Array:
	var result:Array=[]
	var center:=Access.v(lot.p)
	var radius:=Access.v(lot.size).length()*.5+Access.MAX_CONNECTION_M+10.0
	for prop in props:
		if str(prop.get("type","")) not in ["decorative_vehicle","parked_car"] or bool(prop.get("hidden",false)) or prop.get("collisionEnabled",true)==false:continue
		var pos:=Vector2(float(prop.x),float(prop.y))
		var size:=Session.prop_base_size_m(prop)*float(prop.get("scale",1))*Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
		if center.distance_to(pos)>radius+size.length()*.5:continue
		var angle:=deg_to_rad(float(prop.get("rotation",0)))
		var path:=str(prop.get("assetPath",""))
		var texture:Texture2D
		if not path.is_empty():texture=Art.project_sprite(path,prop.get("assetRegion",[]))
		elif prop.get("sourceAppearance") is Dictionary:
			texture=Art.sprite_for_prop(prop.sourceAppearance)
		else:texture=Art.sprite(str(prop.type),0)
		# Same alpha-fitted body and orientation as the preview collider,
		# with a modest advisory clearance margin, not a physical claim.
		var fitted:=Footprint.collision_rect(texture,size*Access.PPM,str(prop.type),path)
		result.append(Access.blocker_box(lot,pos+(fitted.get_center()/Access.PPM).rotated(angle),fitted.size/Access.PPM+Vector2.ONE*.3,angle))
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

static func review(lot: Dictionary, roads: Array[Dictionary],props:Array=[],solid_candidates:Dictionary={},physical_advisory:bool=true) -> Dictionary:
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
	var blockers:=source_solids(lot,props,solid_candidates)
	var throat:=Access.polygon(instance)
	for obstacle in blockers:
		if not Geometry2D.intersect_polygons(throat,obstacle).is_empty():
			cautions.append("solid scenery overlaps the entrance");break
	instance.stall_blockers=blockers+source_road_blockers(lot,roads)
	var bays:=Access.stall_layout(instance)
	var count:=bays.size()
	var occupied:=0
	if physical_advisory:
		var vehicles:=vehicle_blockers(lot,props)
		for vehicle in vehicles:
			if not Geometry2D.intersect_polygons(throat,vehicle).is_empty():
				cautions.append("vehicle overlaps the entrance");break
		for bay in bays:
			for vehicle in vehicles:
				if not Geometry2D.intersect_polygons(bay.corners,vehicle).is_empty():
					occupied+=1;break
	if count==0:cautions.append("no full-size clear stall and aisle fit")
	var status: String="review" if not cautions.is_empty() else "candidate"
	var text: String="%s: %s · %.1f m to road centerline."%["Review entrance" if status=="review" else "Entrance preview",road.name,float(access.gap_m)]
	if not cautions.is_empty():text+=" "+ "; ".join(cautions).capitalize()+"."
	text+=" %d full-size marked bays."%count
	if physical_advisory:text+=" %d occupied by authored vehicles."%occupied
	text+=" Check driving clearance in Test Drive."
	var polygon:=PackedVector2Array()
	for p in Access.polygon(instance):
		polygon.append((center+p.rotated(float(lot.angle)))*Access.PPM)
	return {"status":status,"text":text,"access":access,"polygon":polygon,"road_id":road.id,"center":center*Access.PPM,"stall_blockers":instance.stall_blockers}
