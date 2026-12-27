extends RefCounted
## Signed layers are spaced six metres apart. Ramps interpolate by road station.
const HEIGHT_M := 6.0
const MAX_LAYER := 2
const SURFACE_VEHICLE_Z := 8
# Ground tree crowns cover the surface car's body, wheels and light sprites
# but cannot cover the first raised deck (chunk z=-6, stage 1 + 16).
const SURFACE_CANOPY_Z := 10
# Absolute canvas order for the underground composite. Chunk offsets must
# never move the road behind the surface occluder.
const UNDERGROUND_BACKDROP_Z := 41
const UNDERGROUND_ROAD_Z := 42
const UNDERGROUND_VEHICLE_OFFSET := 48
const UNDERGROUND_BACKDROP_COLOR := Color("20252b")


static func endpoint_layer(road: Dictionary, first: bool) -> int:
	var profile: Dictionary = road.get("elevation", {})
	return int(profile.get("start_layer" if first else "end_layer", 0))


static func authoring_error(road: Dictionary) -> String:
	if not road.has("elevation"):
		return ""
	var raw: Variant = road.elevation
	if not raw is Dictionary or raw.size() not in [2,3,4]:
		return "Road elevation needs start and end layers."
	for key in ["start_layer", "end_layer"]:
		var value: Variant = raw.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) \
				or absf(float(value)) > MAX_LAYER or float(value) != floorf(float(value)):
			return "Road layers must be integers from -2 to 2."
	# Automatic whole-road structures keep the original spline anchors.
	# The baker derives end ramps by distance along the actual spline;
	# point_layers only records the levels touched for editor visibility.
	if raw.has("auto_ramps"):
		if raw.size()!=4 or raw.auto_ramps!=true or not raw.auto_ramps is bool or not raw.get("point_layers") is Array:
			return "Invalid automatic road ramp profile."
		var layers:Array=raw.point_layers
		var points:Array=road.points
		if points.size()<3 or layers.size()!=points.size() or endpoint_layer(road,true)!=0 or endpoint_layer(road,false)!=0:
			return "Automatic ramps need two ground endpoints and an interior deck."
		var deck:Variant=layers[1]
		if typeof(deck) not in [TYPE_INT,TYPE_FLOAT] or (float(deck)!=-1.0 and float(deck)!=1.0) or typeof(layers[0]) not in [TYPE_INT,TYPE_FLOAT] or typeof(layers[-1]) not in [TYPE_INT,TYPE_FLOAT] or layers[0]!=0 or layers[-1]!=0:
			return "Automatic ramps need a single adjacent deck."
		for i in range(1,layers.size()-1):
			if typeof(layers[i]) not in [TYPE_INT,TYPE_FLOAT] or layers[i]!=deck:
				return "Automatic ramps need a single adjacent deck."
		if road.has("jump") or road.has("autoGuardrails") or str(road.get("roadClass","")) in ["onramp","railway"] or str(road.get("surface","")) not in ["asphalt","concrete"]:
			return "Use a regular paved road without jumps or auto guardrails."
		if Vector2(points[0].x,points[0].y).distance_to(Vector2(points[-1].x,points[-1].y))<.12:
			return "Open a closed road before converting it."
		if control_path_length(points)<110.0:
			return "A tunnel or overpass needs at least 110 m along its road."
		return ""
	if raw.size()==4:return "Invalid road elevation profile."
	if raw.has("point_layers"):
		var layers: Variant=raw.point_layers
		if not layers is Array or layers.size()!=road.points.size():return "Choose a layer for every road point."
		for i in layers.size():
			var value: Variant=layers[i]
			if not (value is int or value is float) or not is_finite(float(value)) or absf(float(value))>2 or float(value)!=floorf(float(value)):
				return "Point layers must be integers from -2 to +2."
			if i>0 and (absf(float(value)-float(layers[i-1]))>1 or (value!=layers[i-1] and Vector2(road.points[i].x,road.points[i].y).distance_to(Vector2(road.points[i-1].x,road.points[i-1].y))<50.0)):
				return "Adjacent point layers need at least 50 m per layer change."
		if int(layers[0])!=endpoint_layer(road,true) or int(layers[-1])!=endpoint_layer(road,false):return "Point layers must match endpoints."
		if Vector2(road.points[0].x,road.points[0].y).distance_to(Vector2(road.points[-1].x,road.points[-1].y))<.001 and layers.any(func(v: Variant)->bool:return v!=layers[0]):return "Variable-height closed road is not supported."
		if str(road.get("roadClass",""))=="onramp" and layers.size()>2 and layers.any(func(v: Variant)->bool:return v!=layers[0]):return "Use a regular road for multi-grade on-ramps."
		return ""
	var delta := absi(endpoint_layer(road, true) - endpoint_layer(road, false))
	if delta > 1:
		return "A ramp can connect only adjacent layers."
	var points: Array = road.points
	var length_m := 0.0
	for i in range(1, points.size()):
		length_m += Vector2(points[i-1].x,points[i-1].y).distance_to(Vector2(points[i].x,points[i].y))
	if delta > 0:
		if Vector2(points[0].x,points[0].y).distance_to(Vector2(points[-1].x,points[-1].y)) < .12:
			return "An elevation ramp must have distinct endpoints."
		if length_m < 50.0:
			return "A ramp needs at least 50 m per layer."
	elif length_m < 4.0 and endpoint_layer(road, true) != 0:
		return "An elevated road needs at least 4 m of pavement."
	return ""


static func height_at(road: Dictionary, fraction: float) -> float:
	var profile: Dictionary = road.get("elevation", {})
	var t:=clampf(fraction,0.0,1.0)
	t=lerpf(t,t*t*(3.0-2.0*t),float(road.get("grade_smooth",0.0)))
	return HEIGHT_M * lerpf(float(profile.get("start_layer", 0)),float(profile.get("end_layer", 0)),t)


static func slope_at(road: Dictionary,fraction: float,length_m: float) -> float:
	var t:=clampf(fraction,0.0,1.0)
	var delta:=float(endpoint_layer(road,false)-endpoint_layer(road,true))*HEIGHT_M/maxf(length_m,.001)
	return delta*lerpf(1.0,6.0*t*(1.0-t),float(road.get("grade_smooth",0.0)))


## Preserve existing semantics for obstacle, player, and police target
## bits, reserving a private copy of those three bits per non-ground level.
static func collision_bits(ground_bits: int, height_m: float) -> int:
	var layer := layer_for_height(height_m)
	var result := ground_bits << _collision_shift(layer)
	# Share contact across the band boundary so cars on the same grade ramp
	# do not ghost through each other when one crosses the midpoint first.
	var adjacent := layer + signi(roundi((height_m-layer*HEIGHT_M)*10.0))
	if adjacent != layer and absi(adjacent) <= MAX_LAYER \
			and absf(height_m-layer*HEIGHT_M) >= HEIGHT_M*.5-.4:
		result |= ground_bits << _collision_shift(adjacent)
	return result


static func _collision_shift(layer: int) -> int:
	return 0 if layer == 0 else (layer + MAX_LAYER + (1 if layer < 0 else 0))*3


static func artwork_layer(road: Dictionary) -> int:
	var first := endpoint_layer(road,true)
	var last := endpoint_layer(road,false)
	return first if absi(first) >= absi(last) else last


static func layer_for_height(height_m: float) -> int:
	return clampi(roundi(height_m / HEIGHT_M), -MAX_LAYER, MAX_LAYER)


static func edge_height_at(edge: Dictionary, progress_px: float) -> float:
	var t:=clampf(progress_px / maxf(float(edge.length_px),1.0),0.0,1.0)
	if edge.has("grade_profile"):
		return height_at(edge.grade_profile,lerpf(float(edge.grade_from),float(edge.grade_to),t))
	return lerpf(float(edge.get("start_height_m",0)),float(edge.get("end_height_m",0)),t)


## Only the surface-to-underground approach is excavated. Covered tunnels
## and deeper underground ramps retain their surface roof.
static func is_open_cut(road: Dictionary) -> bool:
	var first := endpoint_layer(road,true)
	var last := endpoint_layer(road,false)
	return mini(first,last) == -1 and maxi(first,last) == 0


## One continuous metre-space trench, including curved approaches. The same
## outline is used by artwork masking, mountain subtraction and side walls.
## Camera visibility is separate from physical collision bands.
static func view_layer(road: Dictionary, physical_layer: int) -> int:
	return 0 if is_open_cut(road) else physical_layer


static func cutout_polygons(road: Dictionary) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if not is_open_cut(road):
		return result
	var path := PackedVector2Array()
	for raw in road.points:
		var p := Vector2(float(raw[0]),float(raw[1]))
		if path.is_empty() or path[-1].distance_to(p) > .01:
			path.append(p)
	if path.size() < 2:
		return result
	var origin := path[0]
	for i in path.size():
		path[i] -= origin
	var outlines := Geometry2D.offset_polyline(path,float(road.width)*.5+1.2,Geometry2D.JOIN_ROUND,Geometry2D.END_BUTT)
	for outline in outlines:
		if outline.size() < 3 or (outlines.size()>1 and Geometry2D.is_polygon_clockwise(outline)):
			continue
		for i in outline.size():
			outline[i] += origin
		result.append(outline)
	return result


static func cutout_walls(road: Dictionary, outline: PackedVector2Array) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var start := Vector2(road.points[0][0],road.points[0][1])
	var finish := Vector2(road.points[-1][0],road.points[-1][1])
	var forward := (Vector2(road.points[1][0],road.points[1][1])-start).normalized()
	var backward := (Vector2(road.points[-2][0],road.points[-2][1])-finish).normalized()
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i+1)%outline.size()]
		# Keep both end planes open; no invisible barrier across the portal.
		if absf((a-start).dot(forward)) < .08 and absf((b-start).dot(forward)) < .08:
			continue
		if absf((a-finish).dot(backward)) < .08 and absf((b-finish).dot(backward)) < .08:
			continue
		if a.distance_to(b) > .05:
			result.append(PackedVector2Array([a,b]))
	return result


## Prevent surface vehicles from falling into the deep end from above;
## underground traffic crosses the same line without touching this band.
static func cutout_portal_cap(road: Dictionary) -> PackedVector2Array:
	var first := endpoint_layer(road,true) < 0
	var raw: Array = road.points[0 if first else -1]
	var inner: Array = road.points[1 if first else -2]
	var p := Vector2(raw[0],raw[1])
	var direction := (Vector2(inner[0],inner[1])-p).normalized()
	var side := Vector2(-direction.y,direction.x)*(float(road.width)*.5+1.2)
	return PackedVector2Array([p-side,p+side])


static func polygon_bounds(poly: PackedVector2Array) -> Rect2:
	var box := Rect2(poly[0],Vector2.ZERO)
	for p in poly:
		box = box.expand(p)
	return box


## Use signed distance in metres and a tiny overlap between the excluded
## half planes. Float32 intersections on a triangulation diagonal must not
## leave a collision sliver inside the excavation.
static func _half_plane(poly: PackedVector2Array, a: Vector2, b: Vector2, inside: bool) -> PackedVector2Array:
	var result := PackedVector2Array()
	if poly.is_empty():return result
	var axis := (b-a).normalized()
	if axis.length_squared()<.5:return result
	var sign_value := 1.0 if inside else -1.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i+1)%poly.size()]
		var dp := axis.cross(p-a)*sign_value + (.002 if inside else -.002)
		var dq := axis.cross(q-a)*sign_value + (.002 if inside else -.002)
		if dp >= 0.0:result.append(p)
		if (dp >= 0.0) != (dq >= 0.0):result.append(p.lerp(q,dp/(dp-dq)))
	return _clean_piece(result)


static func _clean_piece(poly: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in poly:
		if result.is_empty() or result[-1].distance_to(p)>.001:result.append(p)
	if result.size()>1 and result[0].distance_to(result[-1])<=.001:result.remove_at(result.size()-1)
	return result


static func _valid_piece(poly: PackedVector2Array) -> bool:
	if poly.size() < 3:return false
	var area := 0.0
	for i in range(1,poly.size()-1):
		area += (poly[i]-poly[0]).cross(poly[i+1]-poly[0])
	return absf(area) > .0001


static func _convex_parts(poly: PackedVector2Array) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array]=[]
	var clean:=_clean_piece(poly)
	if not _valid_piece(clean):return result
	# Straight/convex trenches are handled in one pass, not as adjacent
	# triangles with an artificial internal diagonal.
	var hull:=Geometry2D.convex_hull(clean)
	if hull.size()>1 and hull[0].distance_to(hull[-1])<.001:hull.remove_at(hull.size()-1)
	var area:=0.0
	var hull_area:=0.0
	for i in range(1,clean.size()-1):area+=(clean[i]-clean[0]).cross(clean[i+1]-clean[0])
	for i in range(1,hull.size()-1):hull_area+=(hull[i]-hull[0]).cross(hull[i+1]-hull[0])
	if absf(absf(area)-absf(hull_area))<.001 and _valid_piece(hull):
		if hull_area<0:hull.reverse()
		result.append(hull)
		return result
	var indices:=Geometry2D.triangulate_polygon(clean)
	for i in range(0,indices.size(),3):
		var triangle:=PackedVector2Array([clean[indices[i]],clean[indices[i+1]],clean[indices[i+2]]])
		if not _valid_piece(triangle):continue
		if (triangle[1]-triangle[0]).cross(triangle[2]-triangle[0])<0:triangle.reverse()
		result.append(triangle)
	return result


## Convex decomposition in local coordinates avoids large-world precision
## loss and preserves enclosed holes without filling clip_polygons contours.
static func subtract_cutouts(subject: PackedVector2Array, cuts: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array]=[]
	if subject.size()<3:return result
	var box:=polygon_bounds(subject)
	var relevant:=false
	for cut in cuts:
		if cut.size()>=3 and box.intersects(polygon_bounds(cut)):
			relevant=true;break
	if not relevant:
		result.append(subject);return result
	var origin:=subject[0]
	var local_subject:=PackedVector2Array()
	for p in subject:local_subject.append(p-origin)
	result=_convex_parts(local_subject)
	for cut in cuts:
		if cut.size()<3 or not box.intersects(polygon_bounds(cut)):continue
		var local_cut:=PackedVector2Array()
		for p in cut:local_cut.append(p-origin)
		for convex in _convex_parts(local_cut):
			var next: Array[PackedVector2Array]=[]
			for piece in result:
				if not polygon_bounds(piece).intersects(polygon_bounds(convex)):
					next.append(piece);continue
				var remainder:=piece
				for edge in convex.size():
					var outside:=_half_plane(remainder,convex[edge],convex[(edge+1)%convex.size()],false)
					if _valid_piece(outside):next.append(outside)
					remainder=_half_plane(remainder,convex[edge],convex[(edge+1)%convex.size()],true)
					if not _valid_piece(remainder):break
			result=next
	for i in result.size():
		var piece:=result[i]
		for j in piece.size():piece[j]+=origin
		result[i]=piece
	return result


## Scanline mask uses exactly the same continuous polygon as physics.
## Per-chunk texture only exists for excavated cells; ordinary maps pay nothing.
static func cutout_mask(cuts: Array[PackedVector2Array], bounds: Rect2) -> ImageTexture:
	var resolution := minf(4.0,2048.0/maxf(bounds.size.x,bounds.size.y))
	var size := Vector2i(maxi(1,ceili(bounds.size.x*resolution)),maxi(1,ceili(bounds.size.y*resolution)))
	var image := Image.create(size.x,size.y,false,Image.FORMAT_L8)
	image.fill(Color.BLACK)
	for cut in cuts:
		var box := polygon_bounds(cut).intersection(bounds)
		if not box.has_area():
			continue
		var first := maxi(0,floori((box.position.y-bounds.position.y)*resolution))
		var last := mini(size.y,ceili((box.end.y-bounds.position.y)*resolution))
		for y in range(first,last):
			var at := bounds.position.y+(float(y)+.5)/resolution
			var hits: Array[float] = []
			for i in cut.size():
				var a := cut[i]
				var b := cut[(i+1)%cut.size()]
				if (a.y > at) != (b.y > at):
					hits.append(a.x+(b.x-a.x)*(at-a.y)/(b.y-a.y))
			hits.sort()
			for i in range(0,hits.size()-1,2):
				var left := clampi(ceili((hits[i]-bounds.position.x)*resolution-.5),0,size.x)
				var right := clampi(ceili((hits[i+1]-bounds.position.x)*resolution-.5),0,size.x)
				if right > left:
					image.fill_rect(Rect2i(left,y,right-left,1),Color.WHITE)
	return ImageTexture.create_from_image(image)


static func masked_material(base: ShaderMaterial, mask: Texture2D, bounds: Rect2) -> ShaderMaterial:
	var instance := base.duplicate() as ShaderMaterial
	instance.set_shader_parameter("terrain_cut_enabled",true)
	instance.set_shader_parameter("terrain_cut_mask",mask)
	instance.set_shader_parameter("terrain_cut_rect",Vector4(bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y))
	return instance

## Polyline length is a conservative authoring check: the production
## spline passes through these anchors and cannot be shorter than its chords.
static func control_path_length(points:Array)->float:
	var length:=0.0
	for i in range(1,points.size()):
		length+=Vector2(points[i-1].x,points[i-1].y).distance_to(Vector2(points[i].x,points[i].y))
	return length


static func auto_ramp_length(length_m:float)->float:
	return minf(75.0,(length_m-10.0)*.5)


## Approximation for editor metrics/selection; the runtime uses baked station.
static func auto_grade_height(road:Dictionary,station:float,length_m:float)->float:
	var ramp:=maxf(.001,auto_ramp_length(length_m))
	var t:=clampf(minf(station,length_m-station)/ramp,0.0,1.0)
	var blend:=clampf(2.0*(.12*ramp/HEIGHT_M-1.0),0.0,1.0)
	return HEIGHT_M*float(road.elevation.point_layers[1])*lerpf(t,t*t*(3.0-2.0*t),blend)


static func auto_grade_profile(points:Array,deck:int)->Dictionary:
	var layers:Array=[]
	layers.resize(points.size())
	layers.fill(deck)
	layers[0]=0
	layers[-1]=0
	return {"start_layer":0,"end_layer":0,"point_layers":layers,"auto_ramps":true}


## One authored road, two ground-level portals and a covered -1 section.
## Curved paths retain every control point, with portals placed by spline station.
## The existing bake derives connected ramps and tunnel sections.
static func whole_tunnel_profile(road: Dictionary) -> Dictionary:
	return whole_grade_profile(road,-1)


static func whole_grade_profile(road: Dictionary, deck_layer: int) -> Dictionary:
	if deck_layer not in [-1,1]:return {"error":"Choose tunnel or overpass."}
	var points: Array=road.points.duplicate(true)
	if road.has("jump") or road.has("autoGuardrails"):
		return {"error":"Remove legacy jumps and auto guardrails before converting to a tunnel."}
	if road.has("elevation"):
		return {"error":"Reset existing road elevations before converting to a tunnel."}
	if str(road.get("roadClass",""))=="onramp" or str(road.get("surface","")) not in ["asphalt","concrete"]:
		return {"error":"Select a regular paved road for a tunnel or overpass."}
	if points.size()<2:
		return {"error":"Select a road with at least two points."}
	var start:=Vector2(points[0].x,points[0].y)
	var finish:=Vector2(points[-1].x,points[-1].y)
	if start.distance_to(finish)<.12:
		return {"error":"Open a closed road before converting it."}
	# A curved road's end may contain several short spans. Reserve the
	# ramps over the complete arc instead of requiring a single straight.
	if points.size()>2:
		var candidate:=road.duplicate(true)
		candidate.elevation=auto_grade_profile(points,deck_layer)
		var validation:=authoring_error(candidate)
		if not validation.is_empty():return {"error":validation}
		return {"points":points,"elevation":candidate.elevation}
	# A two-anchor straight retains the legacy portal-anchor representation.
	var length_m:=start.distance_to(finish)
	if length_m<110.0:
		return {"error":"A tunnel or overpass needs at least 110 m for both ramps and the interior road."}
	var ramp:=minf((length_m-4.1)*.5,maxf(50.02,auto_ramp_length(length_m)))
	var entry:=start.lerp(finish,ramp/length_m)
	var exit:=finish.lerp(start,ramp/length_m)
	points.insert(1,{"x":entry.x,"y":entry.y})
	points.insert(2,{"x":exit.x,"y":exit.y})
	var profile:={"start_layer":0,"end_layer":0,"point_layers":[0,deck_layer,deck_layer,0]}
	var candidate:=road.duplicate(true)
	candidate.points=points
	candidate.elevation=profile
	var error:=authoring_error(candidate)
	if not error.is_empty():return {"error":error}
	return {"points":points,"elevation":profile}


## The UI picks a structure, never a numeric elevation. The bake still
## validates the generated profile and enforces clearances.
static func structure_kind(road: Dictionary) -> String:
	var profile: Dictionary=road.get("elevation",{})
	if profile.is_empty():return "regular"
	var first:=int(profile.get("start_layer",0))
	var last:=int(profile.get("end_layer",0))
	var layers: Array=profile.get("point_layers",[])
	if first==-1 and last==-1 and (layers.is_empty() or layers.all(func(v: Variant)->bool:return int(v)==-1)):return "underground" if float(road.get("width",10))>=36 else "tunnel"
	if layers.is_empty() and mini(first,last)==-1 and maxi(first,last)==0:return "tunnel"
	if layers.is_empty() and mini(first,last)==0 and maxi(first,last)==1:return "overpass"
	if first==0 and last==0 and -1 in layers and not 1 in layers:return "tunnel"
	if first==0 and last==0 and 1 in layers and not -1 in layers:return "overpass"
	if first==1 and last==1 and (layers.is_empty() or layers.all(func(v: Variant)->bool:return int(v)==1)):return "overpass"
	return "legacy"


static func structure_profile(road: Dictionary, kind: String) -> Dictionary:
	if kind not in ["regular","tunnel","underground","overpass"]:return {"error":"Choose a road structure."}
	var next:=road.duplicate(true)
	var previous:=structure_kind(next)
	if kind==previous:return {"road":next}
	if kind in ["tunnel","overpass"] and previous in ["tunnel","overpass"] and next.get("elevation",{}).has("point_layers") and int(next.elevation.start_layer)==0 and int(next.elevation.end_layer)==0:
		var layers: Array=next.elevation.point_layers
		for i in layers.size():layers[i]=-int(layers[i])
		return {"road":next}
	next.erase("elevation")
	if kind=="regular":return {"road":next}
	if next.has("jump") or next.has("autoGuardrails") or str(next.get("roadClass",""))=="onramp" or str(next.get("surface","")) not in ["asphalt","concrete"]:
		return {"error":"Use a regular paved road without a legacy jump or auto guardrails."}
	if kind=="underground":
		next.elevation={"start_layer":-1,"end_layer":-1}
		next.width=maxf(36.0,float(next.get("width",10)))
	else:
		var profile:=whole_grade_profile(next,-1 if kind=="tunnel" else 1)
		if profile.has("error"):return profile
		next.points=profile.points
		next.elevation=profile.elevation
	var error:=authoring_error(next)
	return {"road":next} if error.is_empty() else {"error":error}


static func connected_structure_profile(road: Dictionary, first: int, last: int) -> Dictionary:
	var next:=road.duplicate(true)
	if next.has("jump") or next.has("autoGuardrails") or str(next.get("roadClass",""))=="onramp" or str(next.get("surface","")) not in ["asphalt","concrete"]:
		return {"error":"Use a regular paved road without a legacy jump or auto guardrails."}
	next.elevation={"start_layer":first,"end_layer":last}
	var error:=authoring_error(next)
	return {"road":next} if error.is_empty() else {"error":error}
