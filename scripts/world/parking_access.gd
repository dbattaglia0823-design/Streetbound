extends RefCounted
## Shared geometry for authored parking-lot entrances. Baked lot placement,
## collisions and the road graph remain unchanged: the nearest existing road
## determines only the visible curb break and its drivable asphalt connector.
const PPM := 20.0
const MAX_CONNECTION_M := 26.0
const Footprint=preload("res://scripts/dev/building_selection_footprint.gd")
const Art=preload("res://scripts/world/coast_art.gd")


static func v(raw: Array) -> Vector2:
	return Vector2(float(raw[0]), float(raw[1]))


## A surface parking lot cannot connect to a rail bed or to a ramp/deck
## above/below it. Accept both source editor and baked road dictionaries;
## all-zero profiles are preserved as surface roads in source authoring.
static func road_can_connect(road: Dictionary) -> bool:
	if str(road.get("kind",road.get("roadClass","")))=="railway" or bool(road.get("rail_hidden",false)):
		return false
	var elevation: Dictionary=road.get("elevation",{})
	if int(elevation.get("start_layer",0))!=0 or int(elevation.get("end_layer",0))!=0:
		return false
	for layer in elevation.get("point_layers",[]):
		if int(layer)!=0:return false
	return true


static func _road_local(prop: Dictionary, road_position_px: Vector2) -> Vector2:
	return (road_position_px / PPM - v(prop.p)).rotated(-float(prop.angle))


## Side 0=-X, 1=+X, 2=-Y, 3=+Y. Choose the nearest actual side of the
## rotated rectangle, rather than assuming every lot has an entrance on -X.
static func lot_outline(prop: Dictionary) -> PackedVector2Array:
	var size:=v(prop.size)
	var polygon:=PackedVector2Array()
	for p in prop.get("parking_outline",[]):polygon.append(v(p)*size)
	return polygon

static func lot_contains(prop: Dictionary, local: Vector2) -> bool:
	var outline:=lot_outline(prop)
	if not outline.is_empty():return Geometry2D.is_point_in_polygon(local,outline)
	var half:=v(prop.size)*.5
	return absf(local.x)<=half.x and absf(local.y)<=half.y

static func access_for(prop: Dictionary, road_position_px: Vector2) -> Dictionary:
	var outline:=lot_outline(prop)
	if not outline.is_empty():
		var target:=_road_local(prop,road_position_px)
		var best:=INF
		var entry:=Vector2.ZERO
		var outward:=Vector2.ZERO
		for i in outline.size():
			var a:=outline[i]
			var b:=outline[(i+1)%outline.size()]
			var at:=Geometry2D.get_closest_point_to_segment(target,a,b)
			var gap:=target.distance_to(at)
			if gap>=best:continue
			var normal: Vector2=(b-a).normalized().orthogonal()
			if Geometry2D.is_point_in_polygon(at+normal*.05,outline):normal=-normal
			best=gap;entry=at;outward=normal
		if best>MAX_CONNECTION_M or outward==Vector2.ZERO:return {}
		var side:=0 if outward.x<0 else 1
		if absf(outward.y)>absf(outward.x):side=2 if outward.y<0 else 3
		return {"side":side,"entry":[entry.x,entry.y],"road":[target.x,target.y],"gap_m":best,"outward":[outward.x,outward.y]}

	var half := v(prop.size) * 0.5
	var target := _road_local(prop, road_position_px)
	var edges := [
		[Vector2(-half.x, -half.y), Vector2(-half.x, half.y)],
		[Vector2(half.x, -half.y), Vector2(half.x, half.y)],
		[Vector2(-half.x, -half.y), Vector2(half.x, -half.y)],
		[Vector2(-half.x, half.y), Vector2(half.x, half.y)]
	]
	var best := INF
	var chosen := -1
	for i in edges.size():
		var closest := Geometry2D.get_closest_point_to_segment(
			target, edges[i][0], edges[i][1])
		var distance := target.distance_to(closest)
		if distance < best:
			best = distance
			chosen = i
	if chosen < 0:
		return {}
	var entry := Vector2.ZERO
	var outward := Vector2.ZERO
	match chosen:
		0:
			entry = Vector2(-half.x, clampf(target.y, -half.y * .55, half.y * .55))
			outward = Vector2.LEFT
		1:
			entry = Vector2(half.x, clampf(target.y, -half.y * .55, half.y * .55))
			outward = Vector2.RIGHT
		2:
			entry = Vector2(clampf(target.x, -half.x * .55, half.x * .55), -half.y)
			outward = Vector2.UP
		3:
			entry = Vector2(clampf(target.x, -half.x * .55, half.x * .55), half.y)
			outward = Vector2.DOWN
	var gap := entry.distance_to(target)
	if gap > MAX_CONNECTION_M or gap < .01:
		return {}
	return {"side": chosen, "entry": [entry.x, entry.y],
		"road": [target.x, target.y], "gap_m": gap,
		"outward": [outward.x, outward.y]}


static func width_m(prop: Dictionary) -> float:
	return clampf(float(prop.get("entrance_width", 8.0)), 5.5, 10.0)


## Four corners of the painted driveway (local metres). Both asphalt paint
## and traction use exactly this polygon.
static func polygon(prop: Dictionary) -> PackedVector2Array:
	var access: Dictionary = prop.get("road_access", {})
	if access.is_empty():
		return PackedVector2Array()
	var entry := v(access.entry)
	var target := v(access.road)
	var outward := v(access.outward)
	var tangent := outward.orthogonal()
	var half := width_m(prop) * .5
	var inside := entry - outward * 2.0
	return PackedVector2Array([
		inside - tangent * half,
		inside + tangent * half,
		target + tangent * half,
		target - tangent * half
	])


static func contains_pavement(prop: Dictionary, local_metres: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(local_metres, polygon(prop))


static func paints_access(prop: Dictionary) -> bool:
	return not polygon(prop).is_empty()


## Parking layout in local metres. Direction describes the long axis of a
## parked vehicle, not the aisle; it is independent of the lot's rotation.
const STALL_DEPTH_M := 5.5
const LARGE_STALL_DEPTH_M := 7.4
const AISLE_WIDTH_M := 6.0
const STALL_DIRECTIONS := ["auto","horizontal","vertical"]

static func stall_axis(prop: Dictionary) -> Vector2:
	match str(prop.get("stall_direction","auto")):
		"horizontal":return Vector2.RIGHT
		"vertical":return Vector2.DOWN
	var access: Dictionary=prop.get("road_access",{})
	if not access.is_empty():return Vector2.RIGHT if int(access.get("side",2))>=2 else Vector2.DOWN
	return Vector2.DOWN if float(prop.size[0])>=float(prop.size[1]) else Vector2.RIGHT

static func _stall_inside(corners: PackedVector2Array,outline: PackedVector2Array) -> bool:
	for point in corners:
		if not Geometry2D.is_point_in_polygon(point,outline):return false
	for i in outline.size():
		for j in corners.size():
			if Geometry2D.segment_intersects_segment(outline[i],outline[(i+1)%outline.size()],corners[j],corners[(j+1)%corners.size()])!=null:return false
	return true

## Return three-sided bays anchored to the real outer boundaries, with
## an aisle on the opening side of every bank. Small single-bank lots keep
## the ingress side open; excess depth becomes maneuvering pavement rather
## than arbitrary margins behind floating center stripes.
static func stall_layout(prop: Dictionary) -> Array[Dictionary]:
	var outline:=lot_outline(prop)
	var half:=v(prop.size)*.5
	if outline.size()<3:outline=PackedVector2Array([-half,Vector2(half.x,-half.y),half,Vector2(-half.x,half.y)])
	var across:=stall_axis(prop)
	var along:=Vector2(across.y,-across.x)
	var length:=absf(along.x)*half.x*2.0+absf(along.y)*half.y*2.0
	var breadth:=absf(across.x)*half.x*2.0+absf(across.y)*half.y*2.0
	var width:=clampf(float(prop.get("stall_width",3.0)),2.6,5.2)
	var result: Array[Dictionary]=[]

	var inset:=.5 if breadth<13.5 else 1.0
	var usable:=breadth-2.0*inset
	# A truck-length row is useful only if it doesn't consume an otherwise
	# viable compact row pair. Shorter parcels can retain their compact bays.
	var standard_pairs:=floori(usable/(2.0*STALL_DEPTH_M+AISLE_WIDTH_M))
	var large_pairs:=floori(usable/(2.0*LARGE_STALL_DEPTH_M+AISLE_WIDTH_M))
	var depth:=LARGE_STALL_DEPTH_M if width>=3.2-.001 and usable>=LARGE_STALL_DEPTH_M+AISLE_WIDTH_M and large_pairs>=standard_pairs else STALL_DEPTH_M
	var module:=2.0*depth+AISLE_WIDTH_M
	var pairs:=clampi(floori(usable/module),0,30)
	var single:=pairs==0 and usable>=depth+AISLE_WIDTH_M
	if pairs==0 and not single:return result
	var access: Dictionary=prop.get("road_access",{})
	var reserve_cross:=false
	var entry_station:=0.0
	var entry_across:=0.0
	var entry_along:=0.0
	if not access.is_empty():
		var outward:=v(access.outward)
		reserve_cross=absf(outward.dot(across))>=absf(outward.dot(along))
		entry_station=v(access.entry).dot(along)
		entry_across=outward.dot(across)
		entry_along=outward.dot(along)
	# Ordinary outer ends need only a safe curb clearance, not an unused
	# six-metre strip. A multi-bank lot still requires an actual transverse
	# connection between aisles, at its entrance end (or one default end).
	var side_needs_turn:=false
	if not access.is_empty() and not reserve_cross:
		var entry_depth:=v(access.entry).dot(across)
		var aisle_low:=-breadth*.5+inset+depth
		var aisle_high:=breadth*.5-inset-(0.0 if single else depth)
		side_needs_turn=entry_depth<aisle_low+AISLE_WIDTH_M*.5 or entry_depth>aisle_high-AISLE_WIDTH_M*.5
	var margin_low:=.15
	var margin_high:=margin_low
	if (pairs>1 or side_needs_turn) and not reserve_cross:
		if length>=12.0+width*2.0:
			if entry_along>.5:margin_high=6.0
			else:margin_low=6.0
		else:
			# Small existing driveway lots had no full-width transverse
			# apron; retain their previously valid layout, not fewer bays.
			margin_low=1.0;margin_high=1.0
	# Keep the previous column lattice exactly. Expanding a centered grid
	# by an odd number of bays would otherwise shift every saved car half a
	# stall and paint a new stripe through it. Extend only whole old-grid cells.
	var old_margin:=6.0 if length>=12.0+width*2.0 else 1.0
	var old_columns:=clampi(floori((length-2.0*old_margin)/width),0,120)
	var origin_x:=-float(maxi(1,old_columns))*width*.5
	var first_column:=ceili((-length*.5+margin_low-origin_x)/width-.00001)
	var last_column:=floori((length*.5-margin_high-origin_x-width)/width+.00001)
	var columns:=clampi(last_column-first_column+1,0,120)
	if columns==0:return result
	first_column=clampi(0,first_column,last_column-columns+1) if last_column-first_column+1>120 else first_column
	var first:=-breadth*.5+inset
	var last:=breadth*.5-inset
	var gap:=maxf(0.0,usable-float(pairs)*module)/maxf(1.0,float(pairs-1))
	var blockers:Array=prop.get("stall_blockers",[])
	for row in (1 if single else pairs*2):
		var low_bank:=row%2==0
		if single:low_bank=entry_across>=0.0
		var bank:=floori(float(row)*.5)
		var head_y:=first+float(bank)*(module+gap) if low_bank else first+float(bank)*(module+gap)+module
		if single or pairs==1:head_y=first if low_bank else last
		var direction:=1.0 if low_bank else -1.0
		var open_y:=head_y+direction*depth
		var aisle_y:=open_y+direction*AISLE_WIDTH_M
		for column in columns:
			var grid_column:=first_column+column
			var x: float=origin_x+float(grid_column)*width
			# Reserve the actual transverse ingress column across all banks.
			if reserve_cross and absf(x+width*.5-entry_station)<(width_m(prop)+width)*.5:continue
			var a:=along*x+across*open_y
			var b:=along*x+across*head_y
			var c:=along*(x+width)+across*head_y
			var d:=along*(x+width)+across*open_y
			var corners:=PackedVector2Array([a,b,c,d])
			var aisle:=PackedVector2Array([a,d,along*(x+width)+across*aisle_y,along*x+across*aisle_y])
			if not _stall_inside(corners,outline) or not _stall_inside(aisle,outline):continue
			var blocked:=false
			for obstacle in blockers:
				if not Geometry2D.intersect_polygons(corners,obstacle).is_empty() or not Geometry2D.intersect_polygons(aisle,obstacle).is_empty():
					blocked=true;break
			if blocked:continue
			result.append({"corners":corners,"row":row,"column":grid_column,"head":(b+c)*.5,"open":(a+d)*.5})
	return result

## Conservative solid bounds and surface road strips are local to a lot.
## These are visual-only exclusions; no changes to existing collision/traction.
static func blocker_box(lot: Dictionary, center: Vector2, size:Vector2,angle:float)->PackedVector2Array:
	var half:=size*.5
	var out:=PackedVector2Array()
	for p in [-half,Vector2(half.x,-half.y),half,Vector2(-half.x,half.y)]:
		out.append((center+Vector2(p).rotated(angle)-v(lot.p)).rotated(-float(lot.angle)))
	return out

## Only fit a building when its nominal rectangle could obscure the lot.
## The exact opaque roof rectangle is also the live building collider; a
## transparent sprite border must not erase an otherwise drivable bay.
static func building_blocker(lot:Dictionary,obstacle:Dictionary,center:Vector2,size:Vector2,angle:float)->PackedVector2Array:
	var nominal:=blocker_box(lot,center,size+Vector2.ONE*.3,angle)
	var lot_box:=blocker_box(lot,v(lot.p),v(lot.size),float(lot.angle))
	if not Footprint.is_building_kind(str(obstacle.get("kind",""))) or obstacle.has("downtown_pilot_style") or Geometry2D.intersect_polygons(nominal,lot_box).is_empty():return nominal
	var texture:Texture2D=Art.project_sprite(str(obstacle.asset_path),obstacle.get("asset_region",[])) if obstacle.has("asset_path") else Art.sprite_for_prop(obstacle)
	if texture==null:return nominal
	var fitted:=Footprint.selection_rect(texture,size*PPM)
	return blocker_box(lot,center+(fitted.get_center()/PPM).rotated(angle),fitted.size/PPM+Vector2.ONE*.3,angle)

static func archive_blockers(lot:Dictionary,data:Dictionary)->Array:
	var result:Array=[]
	var center:=v(lot.p)
	var radius:=v(lot.size).length()*.5+2.0
	var chunk:=float(data.chunk_size)
	var first:=Vector2i(((center-Vector2.ONE*radius)/chunk).floor())
	var last:=Vector2i(((center+Vector2.ONE*radius)/chunk).floor())
	var props:Dictionary={}
	var segments:Dictionary={}
	for x in range(first.x,last.x+1):
		for y in range(first.y,last.y+1):
			var cell:Dictionary=data.chunks.get("%d,%d"%[x,y],{})
			for index in cell.get("props",[]):props[int(index)]=true
			for index in cell.get("segments",[]):segments[int(index)]=true
	for index in props:
		var obstacle:Dictionary=data.props[index]
		# Occupancy is not pavement geometry. Authored cars keep real collision
		# but must never delete permanent parking paint when saved/reopened.
		if str(obstacle.kind) in ["decorative_vehicle","parked_car"]:continue
		if str(obstacle.kind)=="guardrail" and 0 not in obstacle.get("guardrail_layers",[0]):continue
		if not bool(obstacle.get("editor_collision_enabled",obstacle.get("solid",false))) and str(obstacle.kind)!="guardrail":continue
		if int(obstacle.get("editor_elevation",0))!=0:continue
		var at:=v(obstacle.p)
		var extent:=v(obstacle.size)
		if str(obstacle.kind) in ["tree","pine","palm","island"]:
			extent=Vector2.ONE*float(obstacle.get("radius",0.0))*2.0
		if center.distance_to(at)>radius+extent.length()*.5:continue
		result.append(building_blocker(lot,obstacle,at,extent,float(obstacle.angle)))
	for index in segments:
		var segment:Dictionary=data.segments[index]
		var road:Dictionary=data.roads[int(segment.road)]
		if not road_can_connect(road):continue
		var a:=v(segment.a)
		var b:=v(segment.b)
		var delta:=b-a
		var width:=float(road.width)+.3
		if delta.length()<.01 or center.distance_to(Geometry2D.get_closest_point_to_segment(center,a,b))>radius+width*.5:continue
		result.append(blocker_box(lot,(a+b)*.5,Vector2(delta.length()+.3,width),delta.angle()))
	return result
