extends RefCounted
## Data-only compact corners for the production world and live map preview.
## Mirrors tools/junction_corner_geometry.py. Do not change approach stations,
## lane cuts, controls, road IDs, authored geometry or the indexed safety radius.
const VERSION := 1
const TOLERANCE := .05


static func eligible(junction: Dictionary) -> bool:
	var arms: Array = junction.get("approaches",[])
	if arms.size()<2:return false
	if arms.size()<3 and not bool(junction.get("street_access",false)) and not bool(junction.get("alley_access",false)):return false
	if str(junction.get("kind","")) in ["merge","lane_transition"]:return false
	if arms.size()<3 and bool(junction.get("track_access",false)):return false
	for flag in ["continuous_bend","road_end_join","tunnel_continuation"]:
		if bool(junction.get(flag,false)):return false
	return true


static func _point(raw: Array) -> Vector2:
	return Vector2(float(raw[0]),float(raw[1]))


static func _raw(p: Vector2) -> Array:
	return [p.x,p.y]


static func _dedupe(points: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2]=[]
	for p in points:
		if result.is_empty() or result[-1].distance_to(p)>.001:result.append(p)
	return result


static func _on_segment(p: Vector2,a: Vector2,b: Vector2) -> bool:
	var v:=b-a
	var length:=v.length()
	if length<=.001:return false
	var projection:float=(p-a).dot(v)/length
	return absf(v.cross(p-a))<=.001*length and projection>=-.001 and projection<=length+.001


static func _intersect(a: Vector2,b: Vector2,c: Vector2,d: Vector2) -> bool:
	var v:=b-a
	var w:=d-c
	var det:=v.cross(w)
	if absf(det)<1e-9:
		return _on_segment(a,c,d) or _on_segment(b,c,d) or _on_segment(c,a,b) or _on_segment(d,a,b)
	var delta:=c-a
	var t:=delta.cross(w)/det
	var u:=delta.cross(v)/det
	return t>=-1e-8 and t<=1.0+1e-8 and u>=-1e-8 and u<=1.0+1e-8


static func _valid_polygon(center: Vector2,polygon: Array[Vector2]) -> bool:
	if polygon.size()<3:return false
	var area:=0.0
	var inside:=false
	var center_on_edge:=false
	for i in polygon.size():
		var a:=polygon[i]
		var b:=polygon[(i+1)%polygon.size()]
		if not a.is_finite() or a.distance_to(b)<=.001:return false
		area+=(a-center).cross(b-center)
		for j in range(i+2,polygon.size()):
			if i==0 and j==polygon.size()-1:continue
			if _intersect(a,b,polygon[j],polygon[(j+1)%polygon.size()]):return false
		if _on_segment(center,a,b):center_on_edge=true
		if (a.y>center.y)!=(b.y>center.y):
			var at_x:=a.x+(center.y-a.y)*(b.x-a.x)/(b.y-a.y)
			if center.x<at_x:inside=not inside
	return absf(area)>=.01 and (inside or center_on_edge) and not Geometry2D.triangulate_polygon(PackedVector2Array(polygon)).is_empty()


## Existing approach array is already angularly ordered by the baker. Keep
## every curb indexed by its actual pair of arms for sidewalk/paint parity.
static func compact(junction: Dictionary) -> Dictionary:
	if not eligible(junction):return {}
	var safe_radius:=float(junction.get("radius",0.0))
	if not is_finite(safe_radius) or safe_radius<=2.0:return {}
	var arms: Array=junction.approaches
	var center:=_point(junction.p)
	if not center.is_finite():return {}
	var edges: Array=[]
	var widths: Array[float]=[]
	for arm in arms:
		if not arm.has("p") or not arm.has("direction") or not arm.has("width"):return {}
		if not arm.p is Array or arm.p.size()!=2 or not arm.direction is Array or arm.direction.size()!=2:return {}
		var p:=_point(arm.p)
		var d:=_point(arm.direction)
		var w:=float(arm.width)
		var length:=d.length()
		if not p.is_finite() or not d.is_finite() or not is_finite(w) or length<.99 or length>1.01 or w<=0.0:return {}
		d/=length
		var n:=Vector2(-d.y,d.x)*w*.5
		edges.append({"right":p-n,"left":p+n,"direction":d})
		widths.append(w)
	var base:=float(widths.max())*.5+6.0
	var square:=str(junction.get("corner_style",""))=="square"
	var polygon: Array[Vector2]=[]
	var curbs: Array=[]
	for i in edges.size():
		var k:=(i+1)%edges.size()
		var da: Vector2=edges[i].direction
		var db: Vector2=edges[k].direction
		var start: Vector2=edges[i].left
		var end: Vector2=edges[k].right
		polygon.append(edges[i].right)
		var det:=da.cross(db)
		var corner: Array[Vector2]=[start,end]
		if absf(det)>.08:
			var handle:=start+da*((end-start).cross(db)/det)
			var valid:=handle.is_finite() and handle.distance_to(center)<=maxf(55.0,base*3.0) and (start-handle).dot(da)>=-TOLERANCE and (end-handle).dot(db)>=-TOLERANCE
			if valid:
				var trim:=minf(minf(1.25,minf(widths[i],widths[k])*.12),minf(start.distance_to(handle),end.distance_to(handle)))
				if square or trim<=.001:
					corner=[start,handle,end]
				else:
					var first:=handle+da*trim
					var last:=handle+db*trim
					corner=[start]
					for n in 13:
						var t:=float(n)/12.0
						var u:=1.0-t
						corner.append(first*u*u+handle*2.0*u*t+last*t*t)
					corner.append(end)
		corner=_dedupe(corner)
		if corner.size()<2:return {}
		polygon.append_array(corner)
		var curve: Array=[]
		for p in corner:curve.append(_raw(p))
		curbs.append(curve)
	polygon=_dedupe(polygon)
	if polygon.size()>1 and polygon[0].distance_to(polygon[-1])<.001:polygon.pop_back()
	if not _valid_polygon(center,polygon):return {}
	var outline: Array=[]
	for p in polygon:
		# The existing streaming radius remains conservative. Never introduce
		# geometry into an unindexed cell on a legacy publication.
		if p.distance_to(center)+2.0>safe_radius+.001:return {}
		outline.append(_raw(p))
	return {"polygon":outline,"curbs":curbs,"radius":safe_radius,"corner_geometry_version":VERSION}


## Recover an exact paved outline when very acute track mouths physically
## overlap and cannot form a single ordered mouth polygon. These are the
## authored local ribbons, not a convex hull or extra connecting road.
static func _path_data(road: Dictionary) -> Dictionary:
	var points: Array[Vector2]=[]
	var lengths: Array[float]=[]
	var distance:=0.0
	for raw in road.get("points",[]):
		var p:=_point(raw)
		if not points.is_empty():distance+=points[-1].distance_to(p)
		points.append(p)
		lengths.append(distance)
	return {"points":points,"lengths":lengths}


static func _sample(data: Dictionary,station: float) -> Vector2:
	var points: Array[Vector2]=data.points
	var lengths: Array[float]=data.lengths
	for i in range(1,points.size()):
		if station<=lengths[i]:
			return points[i-1].lerp(points[i],(station-lengths[i-1])/maxf(lengths[i]-lengths[i-1],1e-9))
	return points[-1]


static func _local_path(road: Dictionary,arm: Dictionary) -> Array[Vector2]:
	var data:=_path_data(road)
	var points: Array[Vector2]=data.points
	var lengths: Array[float]=data.lengths
	if points.size()<2:return []
	var end:=float(arm.station)
	var begin:=float(arm.get("origin_station",end-float(arm.side)*float(arm.get("setback",0.0))))
	if minf(end,begin)<-.1 or maxf(end,begin)>lengths[-1]+.1:return []
	begin=clampf(begin,0.0,lengths[-1])
	end=clampf(end,0.0,lengths[-1])
	if absf(begin-end)<.001:return []
	var lo:=minf(begin,end)
	var hi:=maxf(begin,end)
	var path: Array[Vector2]=[_sample(data,lo)]
	for i in points.size():
		if lengths[i]>lo+.001 and lengths[i]<hi-.001:path.append(points[i])
	path.append(_sample(data,hi))
	if begin>end:path.reverse()
	path=_dedupe(path)
	if path.size()<2 or path[-1].distance_to(_point(arm.p))>.1:return []
	path[-1]=_point(arm.p)
	return path


static func _ribbon(path: Array[Vector2],arm: Dictionary,start_direction:Vector2=Vector2.ZERO) -> PackedVector2Array:
	var half:=float(arm.width)*.5
	var left: Array[Vector2]=[]
	var right: Array[Vector2]=[]
	for i in path.size():
		var p:=path[i]
		var before: Vector2=(p-path[i-1]).normalized() if i else (path[1]-p).normalized()
		var after: Vector2=(path[i+1]-p).normalized() if i+1<path.size() else _point(arm.direction).normalized()
		if i==0 and start_direction!=Vector2.ZERO:before=start_direction;after=start_direction
		if i==path.size()-1:before=after
		var normal:=Vector2(-before.y-after.y,before.x+after.x).normalized()
		var side:=Vector2(-after.y,after.x)
		if normal.length()<.5:normal=side
		var offset:=normal*(half/maxf(.55,normal.dot(side)))
		right.append(p-offset)
		left.append(p+offset)
	left.reverse()
	var polygon:=_dedupe(right+left)
	if not _valid_polygon(path[mini(path.size()-1,floori(float(path.size())*.5))],polygon):return PackedVector2Array()
	return PackedVector2Array(polygon)


static func _contains(p: Vector2,polygon: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(p,polygon):return true
	for i in polygon.size():
		if _on_segment(p,polygon[i],polygon[(i+1)%polygon.size()]):return true
	return false


static func track_union(junction: Dictionary,roads: Array) -> Dictionary:
	if not eligible(junction) or junction.approaches.size()<3:return {}
	var all_alleys:=true
	for arm in junction.approaches:
		var id:=int(arm.road)
		if id<0 or id>=roads.size():return {}
		all_alleys=all_alleys and str(roads[id].get("kind",""))=="alley"
	if not (bool(junction.get("track_access",false)) or bool(junction.get("alley_access",false)) or all_alleys):return {}
	var radius:=float(junction.get("radius",0.0))
	var center:=_point(junction.p)
	var paths: Array=[]
	var parts: Array[PackedVector2Array]=[]
	for arm in junction.approaches:
		var id:=int(arm.road)
		if id<0 or id>=roads.size():return {}
		var path:=_local_path(roads[id],arm)
		if path.size()<2:return {}
		var ribbon:=_ribbon(path,arm)
		if ribbon.size()<3:return {}
		paths.append(path)
		parts.append(ribbon)
	# Retry later pairs if a given pair is separate. A union that has holes
	# or disconnected regions is never substituted for the proven fallback.
	while parts.size()>1:
		var combined:=false
		for i in parts.size():
			for k in range(i+1,parts.size()):
				var merged:=Geometry2D.merge_polygons(parts[i],parts[k])
				if merged.size()!=1:continue
				parts[i]=merged[0]
				parts.remove_at(k)
				combined=true
				break
			if combined:break
		if not combined:return {}
	var outline: Array[Vector2]=[]
	for p in parts[0]:outline.append(p)
	outline=_dedupe(outline)
	if outline.size()>1 and outline[0].distance_to(outline[-1])<.001:outline.pop_back()
	if not _valid_polygon(center,outline):return {}
	var polygon:=PackedVector2Array(outline)
	for path in paths:
		for p in path:
			if not _contains(p,polygon):return {}
	var raw_outline: Array=[]
	for p in outline:
		if p.distance_to(center)+2.0>radius+.001:return {}
		raw_outline.append(_raw(p))
	return {"polygon":raw_outline,"curbs":[],"radius":radius,"corner_geometry_version":VERSION,"corner_union_fallback":true}


static func _inside_road(p: Vector2,road: Dictionary) -> bool:
	var half:=float(road.get("width",0.0))*.5-.075
	if half<=0.0:return false
	var points: Array=road.get("points",[])
	for i in range(1,points.size()):
		var a:=_point(points[i-1])
		var b:=_point(points[i])
		var v:=b-a
		var length:=v.length()
		if length<.001:continue
		var along: float=(p-a).dot(v)/length
		if along<0.0 or along>length:continue
		if absf(v.cross(p-a))/length<half:return true
	return false


## A short dead stub completely embedded in another road is not a visible
## fourth street. Keep its existing graph approach; only the exterior curb
## uses the true through-road edge instead of an isolated curve in asphalt.
static func _embedded_arm(arm: Dictionary,junction: Dictionary,roads: Array) -> bool:
	var id:=int(arm.road)
	if id<0 or id>=roads.size():return false
	var road: Dictionary=roads[id]
	var path:=_path_data(road)
	var points: Array[Vector2]=path.points
	var lengths: Array[float]=path.lengths
	if points.size()<2:return false
	var side:=int(arm.side)
	var station:=float(arm.station)
	var origin:=float(arm.get("origin_station",station-float(side)*float(arm.get("setback",0.0))))
	var available:=lengths[-1]-origin if side>0 else origin
	if available<0.0 or available>12.0:return false
	# A closed loop has no dead terminal arm.
	if points.size()>=4 and points[0].distance_to(points[-1])<.12:return false
	var end:=points[-1] if side>0 else points[0]
	var tangent: Vector2=(points[-1]-points[-2]).normalized() if side>0 else (points[0]-points[1]).normalized()
	var half:=float(arm.width)*.5
	var norm:=Vector2(-tangent.y,tangent.x)*half
	var mouth_dir:=_point(arm.direction).normalized()
	var mouth_n:=Vector2(-mouth_dir.y,mouth_dir.x)*half
	var mouth:=_point(arm.p)
	for other_id in junction.get("roads",[]):
		var other_index:=int(other_id)
		if other_index==id or other_index<0 or other_index>=roads.size():continue
		var other: Dictionary=roads[other_index]
		if available>float(other.width)*.5+1.0:continue
		var all_inside:=true
		for q in [end-norm,end+norm,mouth-mouth_n,mouth+mouth_n,_sample(path,clampf(origin,0.0,lengths[-1]))]:
			if not _inside_road(q,other):
				all_inside=false
				break
		if all_inside:return true
	return false


## A display run keeps its actual adjacent approach indices. This is not a
## road or new collider; it is only the physically exposed curb/walkway edge.
static func curb_runs(junction: Dictionary) -> Array:
	if junction.has("corner_visual_runs"):return junction.corner_visual_runs
	var output: Array=[]
	var arms: Array=junction.get("approaches",[])
	var curbs: Array=junction.get("curbs",[])
	if arms.is_empty():return output
	for i in curbs.size():
		output.append({"points":curbs[i],"first":i%arms.size(),"second":(i+1)%arms.size(),"aligned":curbs.size()==arms.size(),"start":true,"end":true})
	return output


static func _clip_runs(junction: Dictionary,runs: Array,roads: Array) -> Array:
	# Use small exact butted strips inset 7.5 cm; true pavement boundaries
	# survive while stray curb segments wholly inside another lane are cut.
	var strips: Array[PackedVector2Array]=[]
	var center:=_point(junction.p)
	var radius:=float(junction.get("radius",0.0))
	for raw_id in junction.get("roads",[]):
		var id:=int(raw_id)
		if id<0 or id>=roads.size():continue
		var road: Dictionary=roads[id]
		var half:=float(road.width)*.5-.075
		var run_path:=PackedVector2Array()
		# Clip against complete, connected road ribbons. A pile of short
		# rectangles leaves triangular slivers between curved segments.
		for i in range(1,road.points.size()):
			var a:=_point(road.points[i-1])
			var b:=_point(road.points[i])
			if a.distance_to(b)<.001:continue
			var nearby:=center.distance_to(Geometry2D.get_closest_point_to_segment(center,a,b))<=radius+half+2.0
			if nearby:
				if run_path.is_empty():run_path.append(a)
				run_path.append(b)
			elif run_path.size()>=2:
				strips.append_array(Geometry2D.offset_polyline(run_path,half,Geometry2D.JOIN_MITER,Geometry2D.END_BUTT))
				run_path=PackedVector2Array()
		if run_path.size()>=2:
			strips.append_array(Geometry2D.offset_polyline(run_path,half,Geometry2D.JOIN_MITER,Geometry2D.END_BUTT))
	var output: Array=[]
	for run in runs:
		var source:=PackedVector2Array()
		for raw in run.points:source.append(_point(raw))
		if source.size()<2:continue
		var pieces: Array[PackedVector2Array]=[source]
		for strip in strips:
			var next: Array[PackedVector2Array]=[]
			for piece in pieces:
				for part in Geometry2D.clip_polyline_with_polygon(piece,strip):
					if part.size()>=2:next.append(part)
			pieces=next
			if pieces.is_empty():break
		for piece in pieces:
			var path: Array=[]
			for p in piece:path.append(_raw(p))
			if piece[0].distance_to(piece[-1])<.01 and piece.size()==2:continue
			var starts:=bool(run.start) and piece[0].distance_to(source[0])<.01
			var ends:=bool(run.end) and piece[-1].distance_to(source[-1])<.01
			# An isolated clipped piece of an otherwise mouth-connected
			# curb is not a separate sidewalk/island in live traffic.
			if bool(run.aligned) and not starts and not ends:continue
			output.append({"points":path,"first":run.first,"second":run.second,"aligned":run.aligned,
				"start":starts,"end":ends})
	return output


static func apply_visual_curbs(junction: Dictionary,roads: Array) -> void:
	if not eligible(junction) or bool(junction.get("track_access",false)) or bool(junction.get("alley_access",false)):return
	var arms: Array=junction.approaches
	var filtered: Array=[]
	var indices: Array[int]=[]
	for i in arms.size():
		if not _embedded_arm(arms[i],junction,roads):
			filtered.append(arms[i])
			indices.append(i)
	junction.erase("corner_visual_runs")
	var runs:=curb_runs(junction)
	var embedded:=filtered.size()>=3 and filtered.size()<arms.size()
	if embedded:
		var descriptor:=junction.duplicate()
		descriptor.approaches=filtered
		var shape:=compact(descriptor)
		if not shape.is_empty():
			runs=[]
			for i in shape.curbs.size():
				runs.append({"points":shape.curbs[i],"first":indices[i],"second":indices[(i+1)%indices.size()],"aligned":true,"start":true,"end":true})
		else:embedded=false
	# Even a successfully compacted polygon can overlap the curved approach
	# ribbon at an acute angle. Exterior artwork must use the real lane
	# outline rather than treating an accepted polygon as a paint mask.
	junction["corner_visual_runs"]=_clip_runs(junction,runs,roads)
	junction["corner_hidden_arms"]=[]
	if embedded:
		for i in arms.size():
			if not indices.has(i):junction.corner_hidden_arms.append(i)


static func repair_world(data: Dictionary) -> Dictionary:
	var repaired:=0
	var retained:=0
	var unions:=0
	var alley_unions:=0
	for j in data.get("junctions",[]):
		if not j is Dictionary or not eligible(j):continue
		if int(j.get("corner_geometry_version",0))!=VERSION:
			var shape:=compact(j)
			if shape.is_empty():shape=track_union(j,data.get("roads",[]))
			if shape.is_empty():retained+=1
			else:
				j.merge(shape,true)
				repaired+=1
				if bool(shape.get("corner_union_fallback",false)):
					if bool(j.get("track_access",false)):unions+=1
					else:alley_unions+=1
		apply_visual_curbs(j,data.get("roads",[]))
	return {"repaired":repaired,"retained":retained,"track_unions":unions,"alley_unions":alley_unions}


## Drop only redundant centreline samples that lie on a straight segment.
## A short sample beside a 90-degree miter can otherwise reverse its inside
## edge, even though the actual authored path is a perfectly valid elbow.
static func _simplify_path(path:Array[Vector2])->Array[Vector2]:
	var output:Array[Vector2]=[]
	for p in path:
		while output.size()>=2 and Geometry2D.get_closest_point_to_segment(output[-1],output[-2],p).distance_to(output[-1])<.002:
			output.pop_back()
		output.append(p)
	return output


static func _short_terminal(arm:Dictionary,road:Dictionary,roads:Array,arms:Array)->bool:
	var path:=_path_data(road)
	var points:Array[Vector2]=path.points
	var lengths:Array[float]=path.lengths
	if points.size()<2 or points[0].distance_to(points[-1])<.12:return false
	var side:=int(arm.side)
	var origin:=float(arm.get("origin_station",float(arm.station)-side*float(arm.get("setback",0.0))))
	var length:=lengths[-1]-origin if side>0 else origin
	if length<0.0:return false
	var center:=_sample(path,clampf(origin,0.0,lengths[-1]))
	var terminal:=points[-1] if side>0 else points[0]
	for other in arms:
		if int(other.road)==int(arm.road):continue
		var width:=float(other.width)
		var direction:=_point(other.direction).normalized()
		var lateral:=Vector2(-direction.y,direction.x)
		if length<=width*.5+.08 and absf((terminal-center).dot(lateral))<=width*.5+.08 and absf(_point(arm.direction).dot(direction))<.35:return true
	return false


static func _flat_road(road:Dictionary)->bool:
	if int(road.get("grade",0))!=0:return false
	var elevation:Dictionary=road.get("elevation",{})
	if int(elevation.get("start_layer",0))!=0 or int(elevation.get("end_layer",0))!=0:return false
	for layer in elevation.get("point_layers",[]):
		if int(layer)!=0:return false
	return true


## Exact same-grade surface mesh assembled from the authored road ribbons.
## Not a synthetic connector: every edge belongs to a sampled lane strip.
## Accept only a single contiguous same-grade contour; cuts require exposed mouths.
## The established specialized bend/merge/seam/track geometry handles those
## situations. This is derived at load/preview, never edits the saved roads.
static func connected_surface(junction:Dictionary,roads:Array)->Dictionary:
	if int(junction.get("road_layer",0))!=0:return {}
	var arms:Array=junction.get("approaches",[])
	var end_join:=arms.size()==2 and not bool(junction.get("continuous_bend",false)) and not bool(junction.get("road_end_join",false)) and not bool(junction.get("tunnel_continuation",false)) and str(junction.get("kind","")) not in ["merge","lane_transition"]
	if not eligible(junction) and not end_join:return {}
	if bool(junction.get("track_access",false)) or bool(junction.get("alley_access",false)):return {}
	var center:=_point(junction.p)
	var radius:=float(junction.radius)
	var paths:Array=[]
	var intervals:Array=[]
	var surface:=""
	var homogeneous:=true
	for arm in arms:
		var id:=int(arm.road)
		if id<0 or id>=roads.size():return {}
		var road:Dictionary=roads[id]
		var kind:=str(road.get("kind",""))
		var material:=str(road.get("surface","" )).to_upper()
		# Ramps, tracks, dirt and alleys need their own shoulder/height rules.
		if kind in ["track","railway"] or not material in ["ASPHALT","CONCRETE","GRAVEL","DIRT","SAND"] or not _flat_road(road):return {}
		if surface.is_empty():surface=material
		if material!=surface:homogeneous=false
		if not is_equal_approx(float(arm.width),float(road.width)):return {}
		var path:=_local_path(road,arm)
		if path.size()<2:return {}
		paths.append(path)
		var end:=float(arm.station)
		var begin:=float(arm.get("origin_station",end-float(arm.side)*float(arm.get("setback",0.0))))
		intervals.append({"road":id,"from":minf(begin,end),"to":maxf(begin,end)})
	var parts:Array[PackedVector2Array]=[]
	var used:Dictionary={}
	for i in arms.size():
		if used.has(i):continue
		var arm:Dictionary=arms[i]
		var path:Array[Vector2]=paths[i]
		var joined:=false
		for k in range(i+1,arms.size()):
			if used.has(k):continue
			if end_join:
				if not homogeneous or not is_equal_approx(float(arms[k].width),float(arm.width)):continue
			elif int(arms[k].road)!=int(arm.road) or int(arms[k].side)!=-int(arm.side):continue
			var other:Array[Vector2]=paths[k]
			if path[0].distance_to(other[0])>(.05 if end_join else .001):continue
			var continuous:Array[Vector2]=path.duplicate()
			continuous.reverse()
			for n in range(1,other.size()):continuous.append(other[n])
			var ribbon:=_ribbon(_simplify_path(continuous),arms[k],-_point(arm.direction))
			if ribbon.size()<3:continue
			parts.append(ribbon);used[k]=true;joined=true;break
		if not joined:
			if end_join:return {}
			var ribbon:=_ribbon(_simplify_path(path),arm)
			if ribbon.size()<3:return {}
			parts.append(ribbon)
	# Two roads may each extend a few centimetres into the other lane and
	# generate a nominal four-arm crossing although the real streets form an
	# L. Join the two surviving arms as a continuous miter, then union with
	# their actual short terminal ribbons. No phantom rectangular apron.
	var mitered:=false
	if arms.size()>2 and homogeneous:
		var through:Array[int]=[]
		for i in arms.size():
			if not _short_terminal(arms[i],roads[int(arms[i].road)],roads,arms):through.append(i)
		if through.size()==2:
			var a:Dictionary=arms[through[0]]
			var b:Dictionary=arms[through[1]]
			var first:Array[Vector2]=paths[through[0]]
			var second:Array[Vector2]=paths[through[1]]
			if int(a.road)!=int(b.road) and is_equal_approx(float(a.width),float(b.width)) and absf(_point(a.direction).dot(_point(b.direction)))<.35 and first[0].distance_to(second[0])<.15:
				var merged_path:Array[Vector2]=first.duplicate()
				merged_path.reverse()
				for n in range(1,second.size()):merged_path.append(second[n])
				var elbow:=_ribbon(_simplify_path(merged_path),b,-_point(a.direction))
				if elbow.size()>=3:parts.append(elbow);mitered=true
	# Clip in a junction-local coordinate system for stable float precision
	# at widely separated map locations. There must be precisely one contour.
	for i in parts.size():
		for n in parts[i].size():parts[i][n]-=center
	while parts.size()>1:
		var combined:=false
		for i in parts.size():
			for k in range(i+1,parts.size()):
				var merged:=Geometry2D.merge_polygons(parts[i],parts[k])
				if merged.size()!=1:continue
				parts[i]=merged[0];parts.remove_at(k);combined=true;break
			if combined:break
		if not combined:return {}
	var outline:Array[Vector2]=[]
	for p in parts[0]:outline.append(p+center)
	outline=_dedupe(outline)
	if outline.size()>1 and outline[0].distance_to(outline[-1])<.001:outline.pop_back()
	if not _valid_polygon(center,outline):return {}
	var signed_area:=0.0
	for i in outline.size():signed_area+=(outline[i]-center).cross(outline[(i+1)%outline.size()]-center)
	if signed_area<0: outline.reverse()
	var polygon:=PackedVector2Array(outline)
	for p in outline:
		if p.distance_to(center)>radius+.001:return {}
	for path in paths:
		for p in path:
			if not _contains(p,polygon):return {}
	# Every cut is an exposed complete butt edge. If a mouth is buried or
	# overlaps another, keep legacy artwork rather than leave a visual hole.
	var mouths:Array[int]=[]
	var complete:=true
	for arm in arms:
		var p:=_point(arm.p)
		var d:=_point(arm.direction).normalized()
		var n:=Vector2(-d.y,d.x)*float(arm.width)*.5
		var start:=-1
		for i in outline.size():
			if outline[i].distance_to(p-n)<.015 and outline[(i+1)%outline.size()].distance_to(p+n)<.015:start=i;break
		if start<0 or mouths.has(start):complete=false;break
		mouths.append(start)
	var curbs:Array=[]
	for i in (mouths.size() if complete else 0):
		var n:=(mouths[i]+1)%outline.size()
		var end:=mouths[(i+1)%mouths.size()]
		var run:Array=[_raw(outline[n])]
		while n!=end:
			if mouths.has(n):complete=false;break
			n=(n+1)%outline.size()
			run.append(_raw(outline[n]))
		if not complete or run.size()<2:complete=false;break
		curbs.append(run)
	var raw_outline:Array=[]
	for p in outline:raw_outline.append(_raw(p))
	# In a cramped joint, an approach mouth can lie inside another strip.
	# Keep its road artwork and existing exterior-curb resolution; the
	# exact union still replaces the old convex/rounded apron footprint.
	if not complete:curbs=junction.get("curbs",[])
	return {"polygon":raw_outline,"curbs":curbs,"surface_intervals":intervals if complete and homogeneous and surface in ["ASPHALT","CONCRETE"] else [],"connected_surface":true,"connected_miter":mitered or end_join}


## Apply the unified mesh after the legacy archive's width/corner migration.
## A road may have several junctions. Reject ambiguous overlapping cuts
## to keep the intervening authored pavement and all special joins intact.
static func apply_connected_surfaces(data:Dictionary)->int:
	var roads:Array=data.get("roads",[])
	var candidates:Array=[]
	var reserved:Dictionary={}
	for j in data.get("junctions",[]):
		var shape:=connected_surface(j,roads)
		if not shape.is_empty():candidates.append({"junction":j,"shape":shape})
		for arm in j.get("approaches",[]):
			var id:=int(arm.road)
			var end:=float(arm.station)
			var begin:=float(arm.get("origin_station",end-float(arm.side)*float(arm.get("setback",0.0))))
			if not reserved.has(id):reserved[id]=[]
			reserved[id].append({"from":minf(begin,end),"to":maxf(begin,end),"junction":j})
	var count:=0
	var cuts:Dictionary={}
	for candidate in candidates:
		var j:Dictionary=candidate.junction
		var shape:Dictionary=candidate.shape
		var safe:=true
		for span in shape.surface_intervals:
			for prior in reserved.get(int(span.road),[]):
				if is_same(prior.junction,j):continue
				if minf(float(span.to),float(prior.to))-maxf(float(span.from),float(prior.from))>.001:safe=false;break
			if not safe:break
		if not safe:continue
		j.merge(shape,true)
		j.erase("corner_visual_runs")
		apply_visual_curbs(j,roads)
		for span in shape.surface_intervals:
			var id:=int(span.road)
			if not cuts.has(id):cuts[id]=[]
			cuts[id].append({"gap":[span.from,span.to],"roads":j.roads})
		count+=1
	data["connected_surface_cuts"]=cuts
	return count
