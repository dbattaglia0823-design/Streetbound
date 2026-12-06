extends RefCounted
## Road-linked rails use normalized stations and the direction of the stored road.
## The production compiler recomputes actual collision paths from baked splines.
const WIDTH:=.65
const CLEARANCE:=3.0
const DEFAULT_GAP_M:=1.5-WIDTH*.5
const MAX_GAP_M:=100.0

static func ground(road: Dictionary) -> bool:
	var elevation: Dictionary=road.get("elevation",{})
	for layer in elevation.get("point_layers",[elevation.get("start_layer",0),elevation.get("end_layer",0)]):
		if int(layer)!=0:return false
	return true

static func valid(road: Dictionary) -> bool:
	if not road.has("autoGuardrails"):return true
	var settings: Variant=road.autoGuardrails
	if not settings is Dictionary or settings.size()>2 or not ground(road):return false
	for side in settings:
		if side not in ["left","right"]:return false
		var interval: Variant=settings[side]
		if not interval is Array or interval.size() not in [2,3]:return false
		for n in interval:
			if not (n is int or n is float) or not is_finite(float(n)) or float(n)<0 or float(n)>100:return false
		if float(interval[1])<=float(interval[0]):return false
	return true

static func gap_m(interval: Array) -> float:
	return float(interval[2]) if interval.size()==3 else DEFAULT_GAP_M

static func point_at(path: PackedVector2Array, stations: PackedFloat64Array, at: float) -> Vector2:
	var lo:=0
	var hi:=stations.size()-1
	while hi-lo>1:
		var mid: int=(lo+hi)/2
		if stations[mid]<at:lo=mid
		else:hi=mid
	return path[lo].lerp(path[hi],clampf((at-stations[lo])/maxf(.001,stations[hi]-stations[lo]),0,1))

static func _clean(path: PackedVector2Array) -> PackedVector2Array:
	var result:=PackedVector2Array()
	for p in path:
		if result.is_empty() or p.distance_to(result[-1])>.001:result.append(p)
	return result

static func _stations(path: PackedVector2Array) -> PackedFloat64Array:
	var result:=PackedFloat64Array([0.0])
	for i in range(1,path.size()):result.append(result[-1]+path[i].distance_to(path[i-1]))
	return result

static func _slice(path: PackedVector2Array,stations: PackedFloat64Array,start: float,end: float) -> PackedVector2Array:
	if end-start<.001:return PackedVector2Array()
	var result:=PackedVector2Array([point_at(path,stations,start)])
	for i in range(1,path.size()-1):
		if stations[i]>start+.001 and stations[i]<end-.001:result.append(path[i])
	result.append(point_at(path,stations,end))
	return result

static func _reversed(path: PackedVector2Array) -> PackedVector2Array:
	var result:=path.duplicate()
	result.reverse()
	return result

static func _offset(raw: PackedVector2Array,distance: float) -> PackedVector2Array:
	var path:=_clean(raw)
	var out:=PackedVector2Array()
	if path.size()<2:return out
	var normals:=PackedVector2Array()
	for i in range(1,path.size()):
		var tangent: Vector2=(path[i]-path[i-1]).normalized()
		normals.append(Vector2(tangent.y,-tangent.x))
	var closed:=path.size()>3 and path[0].distance_to(path[-1])<.001
	for i in path.size():
		var n:=normals[maxi(0,i-1)]
		var m:=normals[mini(i,normals.size()-1)]
		if closed and (i==0 or i==path.size()-1):n=normals[-1];m=normals[0]
		var den:=1.0+n.dot(m)
		if den<.12:
			out.append(path[i]+n*distance);out.append(path[i]+m*distance)
		else:out.append(path[i]+(n+m)*distance/den)
	return _clean(out)

static func _root(parent: Dictionary,id: String) -> String:
	while str(parent[id])!=id:id=str(parent[id])
	return id

static func _join_key(id: String,side: String,endpoint: int) -> String:
	return id+"|"+side+"|"+str(endpoint)

static func _index_path(grid: Dictionary,path: PackedVector2Array,group: String,half: float) -> void:
	var pad:=half+CLEARANCE+WIDTH
	for i in range(1,path.size()):
		var a:=path[i-1];var b:=path[i]
		var rect:=Rect2(a,Vector2.ZERO).expand(b).grow(pad+2)
		for x in range(floori(rect.position.x/64),floori(rect.end.x/64)+1):
			for y in range(floori(rect.position.y/64),floori(rect.end.y/64)+1):
				var key:=Vector2i(x,y)
				if not grid.has(key):grid[key]=[]
				grid[key].append([group,a,b,half,pad])

static func _safe(p: Vector2,group: String,grid: Dictionary,junction_grid: Dictionary,bounds: Rect2) -> bool:
	if not bounds.has_point(p):return false
	var cell:=Vector2i((p/64.0).floor())
	for j in junction_grid.get(cell,[]):
		if p.distance_to(j[0])<float(j[1])+1.0:return false
	for segment in grid.get(cell,[]):
		var clearance: float=float(segment[3])+WIDTH*.5-.001 if segment[0]==group else float(segment[4])+1.0
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,segment[1],segment[2]))<clearance:return false
	return true

static func _other(side: String) -> String:
	return "right" if side=="left" else "left"

static func preview(roads: Array, paths: Dictionary, bounds: Rect2, width_scale: float,junctions: Array=[]) -> Array[PackedVector2Array]:
	var output: Array[PackedVector2Array]=[]
	var records: Dictionary={}
	var parent: Dictionary={}
	var numeric_ids: Dictionary={}
	for road in roads:
		var id:=str(road.id)
		var path:=_clean(paths.get(id,PackedVector2Array()))
		if path.size()<2:continue
		var stations:=_stations(path)
		records[id]={"road":road,"path":path,"stations":stations,"low":0.0,"high":stations[-1]}
		parent[id]=id
		numeric_ids[int(id.trim_prefix("road-"))]=id
	var joins: Array[Dictionary]=[]
	var occupied: Dictionary={}
	for j in junctions:
		if int(j.get("road_layer",0))!=0:continue
		var arms: Array=j.get("approaches",[])
		for arm in arms:
			var id:=str(numeric_ids.get(int(arm.road),""))
			occupied[id+"|"+str(0 if int(arm.side)>0 else 1)]=true
		if not bool(j.get("continuous_bend",false)) or arms.size()!=2:continue
		var first: Dictionary=arms[0];var last: Dictionary=arms[1]
		var a:=str(numeric_ids.get(int(first.road),""));var b:=str(numeric_ids.get(int(last.road),""))
		if a==b or not records.has(a) or not records.has(b):continue
		if not ground(records[a].road) or not ground(records[b].road):continue
		var bend:=PackedVector2Array()
		for raw in j.get("bend_path",[]):bend.append(Vector2(float(raw[0]),float(raw[1])))
		bend=_clean(bend)
		if bend.size()<2:continue
		var ea:=0 if int(first.side)>0 else 1
		var eb:=0 if int(last.side)>0 else 1
		records[a]["low" if ea==0 else "high"]=clampf(float(first.station),0,float(records[a].stations[-1]))
		records[b]["low" if eb==0 else "high"]=clampf(float(last.station),0,float(records[b].stations[-1]))
		parent[_root(parent,a)]=_root(parent,b)
		joins.append({"a":a,"b":b,"ea":ea,"eb":eb,"bend":bend})
	var ends: Dictionary={}
	for id in records:
		var rec: Dictionary=records[id]
		if not ground(rec.road):continue
		for endpoint in 2:
			var p: Vector2=rec.path[0 if endpoint==0 else -1]
			var cell:=Vector2i((p*1000.0).round())
			if not ends.has(cell):ends[cell]=[]
			ends[cell].append([id,endpoint])
	for end_list in ends.values():
		if end_list.size()!=2:continue
		var a:=str(end_list[0][0]);var b:=str(end_list[1][0])
		var ea:=int(end_list[0][1]);var eb:=int(end_list[1][1])
		if a==b or occupied.has(a+"|"+str(ea)) or occupied.has(b+"|"+str(eb)):continue
		if absf(float(records[a].road.width)-float(records[b].road.width))>.1:continue
		var pa: PackedVector2Array=records[a].path
		var pb: PackedVector2Array=records[b].path
		if ea==1:pa=_reversed(pa)
		if eb==1:pb=_reversed(pb)
		if (pa[1]-pa[0]).normalized().dot((pb[1]-pb[0]).normalized())>-.995:continue
		parent[_root(parent,a)]=_root(parent,b)
		joins.append({"a":a,"b":b,"ea":ea,"eb":eb,"bend":PackedVector2Array([pa[0],pb[0]])})
	var grid: Dictionary={}
	for id in records:
		var rec: Dictionary=records[id]
		var road: Dictionary=rec.road
		var elevation: Dictionary=road.get("elevation",{})
		var layers: Array=elevation.get("point_layers",[elevation.get("start_layer",0),elevation.get("end_layer",0)])
		if layers.all(func(v: Variant)->bool:return int(v)>0) or layers.all(func(v: Variant)->bool:return int(v)<0):continue
		_index_path(grid,_slice(rec.path,rec.stations,rec.low,rec.high),_root(parent,id),float(road.width)*width_scale*.5)
	for j in joins:
		_index_path(grid,j.bend,_root(parent,j.a),maxf(float(records[j.a].road.width),float(records[j.b].road.width))*width_scale*.5)
	var junction_grid: Dictionary={}
	for j in junctions:
		if int(j.get("road_layer",0))!=0 or bool(j.get("continuous_bend",false)):continue
		if not j.has("radius"):continue
		var center:=Vector2(float(j.p[0]),float(j.p[1]))
		var pad:=float(j.radius)*width_scale+3.0
		var rect:=Rect2(center,Vector2.ZERO).grow(pad+2)
		for x in range(floori(rect.position.x/64),floori(rect.end.x/64)+1):
			for y in range(floori(rect.position.y/64),floori(rect.end.y/64)+1):
				var cell:=Vector2i(x,y)
				if not junction_grid.has(cell):junction_grid[cell]=[]
				junction_grid[cell].append([center,pad])
	var pieces: Dictionary={}
	var links: Dictionary={}
	for id in records:
		var rec: Dictionary=records[id]
		var road: Dictionary=rec.road
		if not valid(road):continue
		for side in road.get("autoGuardrails",{}):
			var interval: Array=road.autoGuardrails[side]
			var length: float=rec.stations[-1]
			var path:=_slice(rec.path,rec.stations,maxf(length*float(interval[0])/100,rec.low),minf(length*float(interval[1])/100,rec.high))
			if path.size()<2:continue
			pieces[id+"|"+side]={"id":id,"side":side,"path":path,"offset":float(road.width)*width_scale*.5+WIDTH*.5+gap_m(interval),"ends":[float(interval[0])<=.0001,float(interval[1])>=99.9999]}
	for j in joins:
		for side in ["left","right"]:
			var other: String=_other(side) if int(j.ea)==int(j.eb) else side
			var ka: String=str(j.a)+"|"+side
			var kb: String=str(j.b)+"|"+other
			if not pieces.has(ka) or not pieces.has(kb):continue
			var pa: Dictionary=pieces[ka];var pb: Dictionary=pieces[kb]
			if not pa.ends[j.ea] or not pb.ends[j.eb] or absf(float(pa.offset)-float(pb.offset))>.01:continue
			links[ka+"|"+str(j.ea)]={"key":kb,"end":j.eb,"bend":j.bend}
			links[kb+"|"+str(j.eb)]={"key":ka,"end":j.ea,"bend":_reversed(j.bend)}
	var order: Array=pieces.keys()
	order.sort_custom(func(a: String,b: String)->bool:
		var ac:=links.has(a+"|0") and links.has(a+"|1")
		var bc:=links.has(b+"|0") and links.has(b+"|1")
		return not ac and bc if ac!=bc else a<b)
	var visited: Dictionary={}
	for key in order:
		if visited.has(key):continue
		var entry:=1 if links.has(key+"|0") and not links.has(key+"|1") else 0
		var current: String=key
		var entrance:=entry
		var center:=PackedVector2Array()
		var piece: Dictionary=pieces[key]
		var distance:=float(piece.offset)*(1.0 if piece.side=="left" else -1.0)*(1.0 if entry==0 else -1.0)
		while not visited.has(current):
			visited[current]=true
			var item: Dictionary=pieces[current]
			center.append_array(item.path if entrance==0 else _reversed(item.path))
			var link: Dictionary=links.get(current+"|"+str(1-entrance),{})
			if link.is_empty():break
			current=str(link.key);entrance=int(link.end)
			center.append_array(link.bend)
			if current==key:
				center.append(center[0]);break
		var path:=_offset(center,distance)
		var component:=_root(parent,str(piece.id))
		var run:=PackedVector2Array()
		var samples:=PackedVector2Array()
		if not path.is_empty():samples.append(path[0])
		for i in range(1,path.size()):
			var count:=maxi(1,ceili(path[i-1].distance_to(path[i])/1.5))
			for step in range(1,count+1):samples.append(path[i-1].lerp(path[i],float(step)/count))
		for p in samples:
			if not _safe(p,component,grid,junction_grid,bounds):
				if run.size()>1:output.append(run)
				run=PackedVector2Array();continue
			if not run.is_empty():
				if p.distance_to(run[-1])<.05:continue
				var count:=maxi(1,ceili(p.distance_to(run[-1])/.25))
				var clear:=true
				for step in range(1,count):
					if not _safe(run[-1].lerp(p,float(step)/count),component,grid,junction_grid,bounds):clear=false;break
				if not clear:
					if run.size()>1:output.append(run)
					run=PackedVector2Array()
			run.append(p)
		if run.size()>1:output.append(run)
	return output
