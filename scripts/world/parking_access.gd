extends RefCounted
## Shared geometry for authored parking-lot entrances. Baked lot placement,
## collisions and the road graph remain unchanged: the nearest existing road
## determines only the visible curb break and its drivable asphalt connector.
const PPM := 20.0
const MAX_CONNECTION_M := 26.0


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

## Return three-sided bays, grouped into opposing banks with clear aisles.
## No shared divider is painted twice, and no partial stall crosses the edge.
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
	# End drive lanes connect all parking aisles. Very short lots keep only
	# a small end margin instead of inventing undersized spaces.
	var margin:=6.0 if length>=12.0+width*2.0 else 1.0
	var columns:=clampi(floori((length-2.0*margin)/width),0,120)
	var usable:=breadth-2.0
	var module:=2.0*STALL_DEPTH_M+AISLE_WIDTH_M
	var pairs:=clampi(floori(usable/module),0,30)
	var single:=pairs==0 and usable>=STALL_DEPTH_M+AISLE_WIDTH_M
	if columns==0 or (pairs==0 and not single):return result
	var span:=STALL_DEPTH_M+AISLE_WIDTH_M if single else float(pairs)*module
	var y0: float=-span*.5
	var access: Dictionary=prop.get("road_access",{})
	var reserve_cross:=false
	var entry_station:=0.0
	if not access.is_empty():
		var outward:=v(access.outward)
		reserve_cross=absf(outward.dot(across))>=absf(outward.dot(along))
		entry_station=v(access.entry).dot(along)
	for row in (1 if single else pairs*2):
		var low_bank:=row%2==0
		var base_y:=y0+float(floori(float(row)*.5))*module+(0.0 if low_bank else STALL_DEPTH_M+AISLE_WIDTH_M)
		var head_y:=base_y if low_bank else base_y+STALL_DEPTH_M
		var open_y:=base_y+STALL_DEPTH_M if low_bank else base_y
		for column in columns:
			var x: float=-float(columns)*width*.5+float(column)*width
			if reserve_cross and absf(x+width*.5-entry_station)<(width_m(prop)+width)*.5:continue
			var a:=along*x+across*open_y
			var b:=along*x+across*head_y
			var c:=along*(x+width)+across*head_y
			var d:=along*(x+width)+across*open_y
			var corners:=PackedVector2Array([a,b,c,d])
			if not _stall_inside(corners,outline):continue
			result.append({"corners":corners,"row":row,"column":column,"head":(b+c)*.5,"open":(a+d)*.5})
	return result
