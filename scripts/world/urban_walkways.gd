extends RefCounted
## Stable paired offsets around bends. Urban sidewalks, their kerbs, and the
## seaward boardwalk rail all use the same continuous centreline geometry.
const PATH_WIDTH_SCALE := 1.12
const SIDEWALK_WIDTH_PX := 66.0 * PATH_WIDTH_SCALE
const BOARDWALK_WIDTH_PX := 112.0 * PATH_WIDTH_SCALE
const SIDEWALK_BASE := Color("d7d4c9")
const SIDEWALK_EDGE := Color("929b91")
const SIDEWALK_SEAM := Color("99988f")
const DEFAULT_WIDTH_M := SIDEWALK_WIDTH_PX / 20.0
const MAX_WIDTH_M := 8.0

static func is_loose(road: Dictionary) -> bool:
	return str(road.get("surface","ASPHALT")).to_upper() in ["DIRT","GRAVEL","SAND"]

static func width_px(road: Dictionary) -> float:
	if is_loose(road):return 0.0
	return clampf(float(road.get("sidewalk_width_m",road.get("sidewalkWidth",DEFAULT_WIDTH_M))),0.0,MAX_WIDTH_M)*20.0

static func offset(path: PackedVector2Array, distance_px: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	if path.size() < 2:
		return result
	var closed:=path.size()>3 and path[0].is_equal_approx(path[-1])
	for i in path.size():
		var before := (path[i] - path[maxi(i - 1, 0)]).normalized()
		var after := (path[mini(i + 1, path.size() - 1)] - path[i]).normalized()
		if i == 0:
			before = (path[0]-path[-2]).normalized() if closed else after
		elif i == path.size() - 1:
			after = (path[1]-path[0]).normalized() if closed else before
		if before.length_squared() < 0.5:
			before = after
		if after.length_squared() < 0.5:
			after = before
		var n_before := before.orthogonal()
		var n_after := after.orthogonal()
		var normal := (n_before + n_after).normalized()
		if normal.length_squared() < 0.5:
			normal = n_after
		var projection := normal.dot(n_after)
		# A bounded miter joins bends cleanly without giant spikes at tight turns.
		var factor := minf(1.85, 1.0 / maxf(projection, 0.54))
		result.append(path[i] + normal * distance_px * factor)
	return result


static func urban_sidewalk_center(path: PackedVector2Array, road_width_px: float, side: float, walk_width: float = SIDEWALK_WIDTH_PX) -> PackedVector2Array:
	return offset(path, side * (road_width_px * 0.5 + walk_width * 0.5 - 1.0))


static func urban_sidewalk_outer(path: PackedVector2Array, road_width_px: float, side: float, walk_width: float = SIDEWALK_WIDTH_PX) -> PackedVector2Array:
	return offset(path, side * (road_width_px * 0.5 + walk_width - 1.0))
