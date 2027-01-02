extends RefCounted
## Rebuild draft traffic off the UI thread. Gameplay keeps its saved graph;
## editor lanes use the exact same TrafficNetwork and current road geometry.
const Network=preload("res://scripts/world/traffic_network.gd")
const Corners=preload("res://scripts/world/junction_corner_geometry.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const RANK={"highway":5,"track":5,"arterial":4,"rural":3,"mountain":3,"local":2,"onramp":3,"gravel":1,"driveway":0,"alley":0,"street":0}
var wanted_key:=""
var shown_key:=""
var running_key:=""
var job:=-1
var pending: Dictionary={}
var result: Dictionary={}
var network: RefCounted
var data: Dictionary={}

func request(base: Dictionary, doc: Dictionary, baseline: Dictionary) -> void:
	var roads_json:=JSON.stringify(doc.get("roads",[]))
	# Include baseline geometry and width scale so switching maps cannot
	# accidentally reuse the previous map's network for equal source IDs.
	var initial_json:=JSON.stringify(baseline.get("roads",[]))
	var context:=str(hash(base.get("roads",[])))+"|"+initial_json+"|"+str(doc.get("morrowRoadWidthScale",1.0))
	wanted_key="" if roads_json==initial_json else (context+"|"+roads_json).sha256_text()
	if wanted_key==running_key or wanted_key==shown_key:pending.clear()
	if wanted_key.is_empty():
		shown_key="";network=null;data={};pending.clear()
	elif wanted_key!=shown_key and wanted_key!=running_key:
		pending={"key":wanted_key,"base":base,"roads":doc.roads.duplicate(true),"initial":baseline.roads.duplicate(true),
			"width_scale":float(doc.get("morrowRoadWidthScale",1.0))}

func is_current() -> bool:
	return not wanted_key.is_empty() and wanted_key==shown_key and network!=null

func poll() -> bool:
	var updated:=false
	if job>=0 and WorkerThreadPool.is_task_completed(job):
		WorkerThreadPool.wait_for_task_completion(job)
		job=-1
		if running_key==wanted_key:
			network=result.network;data=result.data;shown_key=running_key;updated=true
		result={};running_key=""
	if job<0 and not wanted_key.is_empty() and wanted_key!=shown_key and not pending.is_empty() and str(pending.get("key",""))==wanted_key:
		var snapshot:=pending
		pending={};running_key=wanted_key
		job=WorkerThreadPool.add_task(func()->void:
			var fresh:=build_data(snapshot.base,snapshot.roads,snapshot.initial,snapshot.width_scale)
			var graph:=Network.new()
			graph.build(fresh)
			result={"data":fresh,"network":graph})
	return updated

func finish() -> void:
	if job>=0:
		WorkerThreadPool.wait_for_task_completion(job)
		job=-1

static func _point(raw: Array) -> Vector2:return Vector2(raw[0],raw[1])

static func build_data(base: Dictionary, source: Array, initial: Array, width_scale: float=1.0) -> Dictionary:
	var originals: Dictionary={}
	for road in initial:originals[str(road.id)]=road
	var roads: Array=[]
	for item in source:
		var id:=int(str(item.id).trim_prefix("road-"))
		var unchanged: bool=originals.has(str(item.id)) and JSON.stringify(originals[str(item.id)])==JSON.stringify(item)
		var road: Dictionary=base.roads[id].duplicate(true) if id<base.roads.size() else {}
		if not unchanged or road.is_empty() or item.get("elevation",{}).get("auto_ramps",false) or road.has("editor_grade_source_id"):
			var points: Array=[]
			for p in Session.road_path(item):points.append([p.x,p.y])
			road={"id":id,"name":str(item.name),"points":points,
				"width":float(item.width)/width_scale*float(base.get("road_width_scale",1.0)),
				"lanes":int(item.lanes),"surface":str(item.surface).to_upper(),
				"kind":{"city":"local","country":"rural","service":"driveway","street":"driveway"}.get(str(item.roadClass),str(item.roadClass))}
		for key in ["junctionStart","junctionEnd","junctionStyle","elevation","sidewalkWidth"]:
			if item.has(key):road[key]=item[key]
			else:road.erase(key)
		if str(item.get("roadClass",""))=="railway":
			road.kind="railway";road.surface="GRAVEL"
		elif road.get("surface","")=="TRACK":road.kind="track"
		elif road.get("surface","")=="GRAVEL" and road.kind!="alley":road.kind="gravel"
		if road.get("surface","")=="TRACK":road.surface="ASPHALT"
		if item.has("trafficEnabled"):road["traffic_enabled"]=bool(item.trafficEnabled)
		else:road.erase("traffic_enabled")
		# Endpoint identity follows geometry, including new/reversed road joins.
		for end in ["start","end"]:
			var p:=_point(road.points[0] if end=="start" else road.points[-1])
			road[end]="%.2f,%.2f"%[p.x,p.y]
		roads.append(road)
	return {"roads":roads,"junctions":_junctions(roads)}

## Geometry-only preview for compact maps. The traffic graph still builds
## asynchronously. Map source IDs are not necessarily dense after layer
## filtering, so translate internal topology indices back to source IDs.
static func visual_junctions(base: Dictionary, source: Array, initial: Array, width_scale: float=1.0) -> Array:
	var built:=build_data(base,source,initial,width_scale)
	for junction in built.junctions:
		for i in junction.roads.size():junction.roads[i]=int(built.roads[int(junction.roads[i])].id)
		for arm in junction.approaches:arm.road=int(built.roads[int(arm.road)].id)
		for key in ["ramp_road","through_road"]:
			if junction.has(key):junction[key]=int(built.roads[int(junction[key])].id)
	return built.junctions


static func _project(road: Dictionary, p: Vector2) -> float:
	var best:=INF
	var station:=0.0
	for i in range(1,road.points.size()):
		var a:=_point(road.points[i-1]);var b:=_point(road.points[i])
		var t:=clampf((p-a).dot(b-a)/maxf(.000001,(b-a).length_squared()),0,1)
		var distance:=p.distance_squared_to(a.lerp(b,t))
		if distance<best:best=distance;station=float(road._stations[i-1])+a.distance_to(b)*t
	return station

static func _sample(road: Dictionary, station: float) -> Vector2:
	var s:=clampf(station,0,road._stations[-1])
	var low:=0;var high: int=road.points.size()-1
	while high-low>1:
		var mid: int=(low+high)/2
		if road._stations[mid]<s:low=mid
		else:high=mid
	return _point(road.points[low]).lerp(_point(road.points[high]),
		(s-float(road._stations[low]))/maxf(.000001,float(road._stations[high])-float(road._stations[low])))

static func _event(events: Array, cells: Dictionary, p: Vector2, a: int, b: int,layer: int,alley_access: bool=false) -> void:
	var cell:=Vector2i((p/8).floor())
	for x in range(cell.x-1,cell.x+2):
		for y in range(cell.y-1,cell.y+2):
			for index in cells.get(Vector2i(x,y),[]):
				if int(events[index].layer)==layer and bool(events[index].alley_access)==alley_access and (not alley_access or (events[index].roads.has(a) and events[index].roads.has(b))) and p.distance_to(events[index].point)<3:
					events[index].roads[a]=true;events[index].roads[b]=true;return
	if not cells.has(cell):cells[cell]=[]
	cells[cell].append(events.size())
	events.append({"point":p,"roads":{a:true,b:true},"layer":layer,"alley_access":alley_access})

static func flat_surface(road: Dictionary) -> bool:
	var profile: Dictionary=road.get("elevation",{})
	if int(profile.get("start_layer",0))!=0 or int(profile.get("end_layer",0))!=0:return false
	for layer in profile.get("point_layers",[]):
		if int(layer)!=0:return false
	return true


## Only matching road decks may connect. Slopes join at endpoints only.
static func _join_layer(road: Dictionary,p: Vector2) -> int:
	var profile: Dictionary=road.get("elevation",{})
	if profile.is_empty():return 0
	var first:=int(profile.get("start_layer",0))
	var last:=int(profile.get("end_layer",0))
	if p.distance_to(_point(road.points[0]))<=.12:return first
	if p.distance_to(_point(road.points[-1]))<=.12:return last
	if bool(profile.get("auto_ramps",false)) and profile.get("point_layers",[]).size()>=3:
		var total:=float(road._stations[-1])
		var station:=_project(road,p)
		var deck:=int(profile.point_layers[1])
		return deck if absf(Elevation.auto_grade_height(road,station,total)-float(deck)*Elevation.HEIGHT_M)<.001 else 99
	if first!=last:return 99
	for layer in profile.get("point_layers",[]):
		if int(layer)!=first:return 99
	return first

static func _try_event(events: Array,cells: Dictionary,roads: Array,p: Vector2,a: int,b: int) -> void:
	var first:=_join_layer(roads[a],p)
	if first!=99 and first==_join_layer(roads[b],p):
		var alley_access: bool=(str(roads[a].kind)=="alley")!=(str(roads[b].kind)=="alley")
		_event(events,cells,p,a,b,first,alley_access)

static func _closed_road(road: Dictionary) -> bool:
	return road.points.size()>=4 and _point(road.points[0]).distance_to(_point(road.points[-1]))<.12

static func _end_seam(arms: Array,center: Vector2) -> Dictionary:
	var a: Dictionary=arms[0]
	var b: Dictionary=arms[1]
	var da:=_point(a.direction)
	var db:=_point(b.direction)
	var axis: Vector2=(da-db).normalized()
	if axis.length_squared()<.5:return {}
	var normal:=axis.orthogonal()
	var half: float=(float(a.width)+float(b.width))*.25/maxf(.5,absf(axis.dot(da)))
	var left:=center+normal*half
	var right:=center-normal*half
	var ar:=_point(a.p)-da.orthogonal()*float(a.width)*.5
	var al:=_point(a.p)+da.orthogonal()*float(a.width)*.5
	var br:=_point(b.p)-db.orthogonal()*float(b.width)*.5
	var bl:=_point(b.p)+db.orthogonal()*float(b.width)*.5
	var outline:=PackedVector2Array([ar,al,left,br,bl,right])
	if Geometry2D.triangulate_polygon(outline).is_empty() or Geometry2D.triangulate_polygon(PackedVector2Array([ar,al,left,right])).is_empty() or Geometry2D.triangulate_polygon(PackedVector2Array([br,bl,right,left])).is_empty():return {}
	var polygon: Array=[]
	for point in outline:polygon.append([point.x,point.y])
	return {"polygon":polygon,"curbs":[[[al.x,al.y],[left.x,left.y],[br.x,br.y]],[[bl.x,bl.y],[right.x,right.y],[ar.x,ar.y]]],
		"halves":[[[ar.x,ar.y],[al.x,al.y],[left.x,left.y],[right.x,right.y]],[[br.x,br.y],[bl.x,bl.y],[right.x,right.y],[left.x,left.y]]],"seam":[[left.x,left.y],[right.x,right.y]]}

static func _junctions(roads: Array) -> Array:
	var grid: Dictionary={}
	var events: Array=[];var cells: Dictionary={};var tested: Dictionary={}
	for id in roads.size():
		var road: Dictionary=roads[id]
		var stations: Array[float]=[0.0]
		for i in range(1,road.points.size()):stations.append(stations[-1]+_point(road.points[i-1]).distance_to(_point(road.points[i])))
		road._stations=stations
		if not RANK.has(str(road.kind)):continue
		for i in range(1,road.points.size()):
			var a:=_point(road.points[i-1]);var b:=_point(road.points[i])
			var begin:=Vector2i((a.min(b)/32).floor());var end:=Vector2i((a.max(b)/32).floor())
			for x in range(begin.x,end.x+1):
				for y in range(begin.y,end.y+1):
					var key:=Vector2i(x,y)
					if not grid.has(key):grid[key]=[]
					for segment in grid[key]:
						if int(segment.road)==id:continue
						var pair:=Vector4i(id,i,int(segment.road),int(segment.index))
						if tested.has(pair):continue
						tested[pair]=true
						var crossing: Variant=Geometry2D.segment_intersects_segment(a,b,segment.a,segment.b)
						if crossing!=null:_try_event(events,cells,roads,crossing,id,int(segment.road))
					grid[key].append({"road":id,"index":i,"a":a,"b":b})
	# Collinear segments sharing an endpoint have no unique intersection
	# in Geometry2D.segment_intersects_segment. Register exact endpoint
	# joins explicitly so straight lane-count transitions are not lost.
	var endpoints: Dictionary={}
	for id in roads.size():
		var road: Dictionary=roads[id]
		if not RANK.has(str(road.kind)):continue
		for raw in [road.points[0],road.points[-1]]:
			var p:=_point(raw)
			var key:=Vector2i((p/4.0).floor())
			for x in range(key.x-1,key.x+2):
				for y in range(key.y-1,key.y+2):
					for other in endpoints.get(Vector2i(x,y),[]):
						var other_road: Dictionary=roads[int(other.road)]
						var tolerance:=maxf(.12,minf(4.0,minf(float(road.width),float(other_road.width))*.25)) if flat_surface(road) and flat_surface(other_road) else .12
						if int(other.road)!=id and p.distance_to(other.point)<=tolerance:
							_try_event(events,cells,roads,p.lerp(other.point,.5),id,int(other.road))
			if not endpoints.has(key):endpoints[key]=[]
			endpoints[key].append({"road":id,"point":p})
	# An underground endpoint may stop at the target pavement edge rather
	# than its centerline. Mirror the authoritative bake's same-grade
	# angled footprint join; don't connect parallel lanes or other decks.
	var largest_half:=0.0
	for road in roads:largest_half=maxf(largest_half,float(road.width)*.5)
	for id in roads.size():
		var road:Dictionary=roads[id]
		if not RANK.has(str(road.kind)):continue
		for end in [false,true]:
			var p:=_point(road.points[-1 if end else 0])
			var inward:=_point(road.points[-2 if end else 1])
			var outward:Vector2=(p-inward).normalized()
			var layer:=_join_layer(road,p)
			if layer>=0 or _join_layer(road,p-outward*.2)!=layer:continue
			var search:=largest_half+float(road.width)*.5
			var low:=Vector2i(((p-Vector2.ONE*search)/32).floor())
			var high:=Vector2i(((p+Vector2.ONE*search)/32).floor())
			var best_gap:=INF
			var best_id:=-1
			var best_point:=Vector2.ZERO
			for x in range(low.x,high.x+1):
				for y in range(low.y,high.y+1):
					for segment in grid.get(Vector2i(x,y),[]):
						var target_id:=int(segment.road)
						if target_id==id:continue
						var target:Dictionary=roads[target_id]
						var q:=Geometry2D.get_closest_point_to_segment(p,segment.a,segment.b)
						var tangent:Vector2=(Vector2(segment.b)-Vector2(segment.a)).normalized()
						if _join_layer(target,q)!=layer or _join_layer(target,q-tangent*.2)!=layer or _join_layer(target,q+tangent*.2)!=layer:continue
						var gap:=p.distance_to(q)
						if gap<=.12 or gap>=best_gap or gap>float(target.width)*.5+float(road.width)*.375:continue
						if outward.dot((q-p).normalized())<.35:continue
						var at_end:=minf(q.distance_to(_point(target.points[0])),q.distance_to(_point(target.points[-1])))<=.12
						if not at_end and absf(outward.cross(tangent))<.27:continue
						if events.any(func(event:Dictionary)->bool:return int(event.layer)==layer and event.roads.has(id) and event.roads.has(target_id) and p.distance_to(event.point)<maxf(20.0,minf(float(road.width),float(target.width))*.65)):continue
						best_gap=gap;best_id=target_id;best_point=q
			if best_id>=0:_event(events,cells,p.lerp(best_point,.5),id,best_id,layer)
	var junctions: Array=[]
	for event in events:
		var center: Vector2=event.point
		var arms: Array=[]
		var end_join: bool=event.roads.size()==2
		for identity in event.roads:
			var candidate: Dictionary=roads[int(identity)]
			if _closed_road(candidate) or minf(center.distance_to(_point(candidate.points[0])),center.distance_to(_point(candidate.points[-1])))>maxf(1.0,minf(4.0,float(candidate.width)*.25)):end_join=false
		for identity in event.roads:
			var road: Dictionary=roads[int(identity)]
			var station:=_project(road,center)
			for side in [-1,1]:
				var origin: float=station
				var total: float=road._stations[-1]
				if _closed_road(road):
					if station<.12 and side<0:origin=total
					elif total-station<.12 and side>0:origin=0.0
				var available: float=origin if side<0 else total-origin
				if available<.5 or (end_join and available<=maxf(1.0,minf(4.0,float(road.width)*.25))):continue
				arms.append({"road":int(identity),"side":side,"origin":origin,"available":available,
					"direction":(_sample(road,origin+side*minf(5,available))-_sample(road,origin)).normalized(),"width":float(road.width)})
		var has_track:=false
		var has_access:=false
		for arm in arms:
			if str(roads[int(arm.road)].kind)=="track":has_track=true
			else:has_access=true
		var track_access:=has_track and has_access
		var merge: Dictionary={}
		if arms.size()==3 and not track_access:
			for ramp in arms:
				var ramp_road: Dictionary=roads[int(ramp.road)]
				var at_end := int(ramp.side)==-1
				var key := "junctionEnd" if at_end else "junctionStart"
				var mode := str(ramp_road.get(key,"auto"))
				if str(ramp_road.kind)=="onramp" and int(ramp_road.get("lanes",1))==2:
					if mode=="merge":mode="intersection"
				elif mode=="auto" and at_end and str(ramp_road.kind)=="onramp":mode="merge"
				if mode!="merge" or absf(float(ramp.origin)-(float(ramp_road._stations[-1]) if at_end else 0.0))>.15:
					continue
				var others: Array=arms.filter(func(a: Dictionary)->bool:return a!=ramp)
				if Vector2(others[0].direction).dot(Vector2(others[1].direction))>-.85:
					continue
				if str(roads[int(others[0].road)].kind) not in ["highway","arterial","rural","local"] or str(roads[int(others[1].road)].kind) not in ["highway","arterial","rural","local"]:
					continue
				for target in others:
					var direction: Vector2=target.direction
					var approach: Vector2=ramp.direction
					if direction.dot(-approach)>=(-.001 if ramp_road.get(key)=="merge" else .7071) and direction.cross(approach)>=.087:
						var opposite: Dictionary=others[1] if target==others[0] else others[0]
						merge={"ramp_road":int(ramp.road),"ramp_side":int(ramp.side),"main_road":int(target.road),"merge_side":int(target.side),"through_road":int(opposite.road),"through_side":int(opposite.side)}
		arms.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return a.width>b.width)
		var unique: Array=[]
		for arm in arms:
			var duplicate:=false
			for prior in unique:
				if Vector2(arm.direction).dot(prior.direction)>.998:duplicate=true;break
			if not duplicate:unique.append(arm)
		arms=unique
		if arms.size()<2:continue
		var lane_transition: bool=false
		if arms.size()==2 and int(arms[0].road)!=int(arms[1].road) and Vector2(arms[0].direction).dot(arms[1].direction)<-.94:
			var first: Dictionary=roads[int(arms[0].road)]
			var second: Dictionary=roads[int(arms[1].road)]
			lane_transition=first.kind in ["highway","arterial","rural","mountain","local"] and second.kind in ["highway","arterial","rural","mountain","local"] and first.surface=="ASPHALT" and second.surface=="ASPHALT" and maxi(2,int(first.lanes))!=maxi(2,int(second.lanes))
		if not track_access and arms.size()==2 and Vector2(arms[0].direction).dot(arms[1].direction)<-.9995 and absf(float(arms[0].width)-float(arms[1].width))<.1 and not lane_transition:
			var separation:=_sample(roads[int(arms[0].road)],float(arms[0].origin)).distance_to(_sample(roads[int(arms[1].road)],float(arms[1].origin)))
			if separation<.12:continue
		var minor:=false
		var major:=false
		for arm in arms:
			var source: Dictionary=roads[int(arm.road)]
			if str(source.kind) in ["driveway","street","alley"] or bool(source.get("street_access",false)):minor=true
			else:major=true
		minor=not track_access and merge.is_empty() and (bool(event.alley_access) or (minor and major))
		var continuous_bend := false
		if not track_access and not minor and end_join and arms.size()==2 and merge.is_empty() and not lane_transition:
			var ra: Dictionary=roads[int(arms[0].road)]
			var rb: Dictionary=roads[int(arms[1].road)]
			var dot := Vector2(arms[0].direction).dot(Vector2(arms[1].direction))
			continuous_bend=dot>=-.9995 and dot<=.45 and absf(float(ra.width)-float(rb.width))<.1 and int(ra.lanes)==int(rb.lanes) and ra.surface==rb.surface and ra.surface in ["ASPHALT","CONCRETE","GRAVEL","DIRT","SAND"] and flat_surface(ra) and flat_surface(rb) and ra.get("junctionStyle","rounded")!="square" and rb.get("junctionStyle","rounded")!="square" and ra.get("junctionStart" if int(arms[0].side)>0 else "junctionEnd","auto")!="square" and rb.get("junctionStart" if int(arms[1].side)>0 else "junctionEnd","auto")!="square" and minf(float(arms[0].available),float(arms[1].available))>=float(ra.width)*1.15
		var direct_end_join:=false
		if end_join and arms.size()==2 and not track_access and not bool(event.alley_access) and merge.is_empty() and not lane_transition and int(event.layer)==0:
			var first: Dictionary=roads[int(arms[0].road)]
			var second: Dictionary=roads[int(arms[1].road)]
			direct_end_join=Vector2(arms[0].direction).dot(arms[1].direction)<.45 and flat_surface(first) and flat_surface(second) and (first.surface!=second.surface or (first.kind=="alley" and second.kind=="alley"))
		var common_bend_cap:=INF
		if continuous_bend:
			for arm in arms:
				common_bend_cap=minf(common_bend_cap,minf(float(arm.available)*.70,float(roads[int(arm.road)]._stations[-1])*.46))
		var square:=false
		for arm in arms:
			var source: Dictionary=roads[int(arm.road)]
			var endpoint: bool=absf(float(arm.origin)-(float(source._stations[-1]) if int(arm.side)<0 else 0.0))<.15
			if str(source.get("junctionStyle","rounded"))=="square" or (endpoint and str(source.get("junctionEnd" if int(arm.side)<0 else "junctionStart","auto"))=="square"):square=true
		var mouth:=PackedVector2Array()
		var common_base:=0.0
		for arm in arms:common_base=maxf(common_base,float(arm.width)*.5+6.0)
		for arm in arms:
			var clearance:=1.0 if minor else common_base
			if continuous_bend:clearance=maxf(clearance,float(arm.width)*1.25+4.0)
			if lane_transition:clearance=maxf(maxf(float(arms[0].width),float(arms[1].width))*.5+6,18+8*absi(int(roads[int(arms[0].road)].lanes)-int(roads[int(arms[1].road)].lanes)))
			for other in arms:
				if other==arm:continue
				var cosine:=Vector2(arm.direction).dot(other.direction)
				var sine:=absf(Vector2(arm.direction).cross(other.direction))
				if minor and sine>.15:clearance=maxf(clearance,(float(other.width)*.5+float(arm.width)*.5*absf(cosine))/sine+1.0)
				elif not minor and cosine>0 and sine>.025:clearance=maxf(clearance,(float(other.width)*.5+float(arm.width)*.5*cosine)/sine+3.0)
			var road: Dictionary=roads[int(arm.road)]
			var setback:=minf(60 if lane_transition else 40,minf(clearance,float(arm.available)*.7))
			# Opposite bends on a short connector must never consume the same pavement.
			if continuous_bend:setback=minf(setback,common_bend_cap)
			elif direct_end_join:setback=minf(setback,minf(maxf(2.0,float(arm.width)*.85),float(arm.available)*.46))
			arm.station=float(arm.origin)+int(arm.side)*setback
			arm["setback"]=setback
			var p:=_sample(road,float(arm.station))
			var direction:=(_sample(road,float(arm.station)+int(arm.side)*.4)-_sample(road,float(arm.station)-int(arm.side)*.4)).normalized()
			var normal:=Vector2(-direction.y,direction.x)*float(arm.width)*.5
			mouth.append(p+normal);mouth.append(p-normal)
			arm.control="stop" if arms.size()>=3 else "none"
			arm.p=[p.x,p.y];arm.direction=direction
			arm["origin_station"]=arm.origin
			arm.erase("origin");arm.erase("available")
		for arm in arms:
			var direction: Vector2=arm.direction
			arm.direction=[direction.x,direction.y]
		var polygon: Array=[]
		for p in Geometry2D.convex_hull(mouth):polygon.append([p.x,p.y])
		var bend_path: Array=[]
		var curbs: Array=[]
		var rounded: Dictionary=_mouth_polygon(arms,center,square)
		if not rounded.is_empty():polygon=rounded.polygon;curbs=rounded.curbs
		if continuous_bend:
			var a: Dictionary=arms[0]
			var b: Dictionary=arms[1]
			var p0:=_point(a.p)
			var p1:=_point(b.p)
			var da:=_point(a.direction)
			var db:=_point(b.direction)
			var det:=da.cross(db)
			var handle:=p0+da*((p1-p0).cross(db)/det) if absf(det)>.01 else p0
			var chord:=p0.distance_to(p1)
			if absf(det)>.01 and (handle-p0).dot(da)<0.0 and (p1-handle).dot(db)>0.0 and maxf(handle.distance_to(p0),handle.distance_to(p1))<=chord*1.5:
				var left: Array=[]
				var right: Array=[]
				for i in 25:
					var u:=float(i)/24.0
					var p:=p0.lerp(handle,u).lerp(handle.lerp(p1,u),u)
					var tangent: Vector2=(handle-p0).lerp(p1-handle,u).normalized()
					var normal:=Vector2(-tangent.y,tangent.x)*lerpf(float(a.width),float(b.width),u)*.5
					bend_path.append([p.x,p.y])
					left.append([p.x+normal.x,p.y+normal.y])
					right.append([p.x-normal.x,p.y-normal.y])
				left.reverse()
				var candidate: Array=right+left
				var poly:=PackedVector2Array()
				for raw in candidate:poly.append(_point(raw))
				if not Geometry2D.triangulate_polygon(poly).is_empty():
					polygon=candidate
					curbs=[right,left]
				else:continuous_bend=false
			else:continuous_bend=false
		var seam: Dictionary={}
		if direct_end_join and not continuous_bend:
			seam=_end_seam(arms,center)
			if not seam.is_empty():polygon=seam.polygon;curbs=seam.curbs
		var control:="lane_transition" if lane_transition else "none"
		if arms.size()>=3:
			var ranks: Array=[]
			for arm in arms:ranks.append(int(RANK[str(roads[int(arm.road)].kind)]))
			var all_way: bool=arms.size()>=4 and ranks.min()==ranks.max() and int(ranks.max())<=4
			var pair: Array=[];var score:=-INF
			for i in arms.size():
				for k in range(i+1,arms.size()):
					var dot:=_point(arms[i].direction).dot(_point(arms[k].direction))
					var same: bool=roads[int(arms[i].road)].name==roads[int(arms[k].road)].name
					if dot<-.45 or (same and dot<.3):
						var rank: float=mini(ranks[i],ranks[k])*100+(25 if same else 0)-dot*10
						if rank>score:score=rank;pair=[i,k]
			control="priority" if not pair.is_empty() and not all_way else "all_way_stop"
			if control=="priority":
				for index in pair:arms[index].control="none"
		if minor:
			control="priority"
			for arm in arms:
				var source: Dictionary=roads[int(arm.road)]
				arm.control="stop" if str(source.kind) in ["driveway","street","alley"] or bool(source.get("street_access",false)) else "none"
		if not merge.is_empty():
			control="merge"
			for arm in arms:arm.control="yield" if int(arm.road)==int(merge.ramp_road) else "none"
		if track_access:
			control="priority"
			for arm in arms:arm.control="none" if str(roads[int(arm.road)].kind)=="track" else "yield"
		var radius:=0.0
		for raw in polygon:radius=maxf(radius,center.distance_to(_point(raw)))
		var junction: Dictionary={"p":[center.x,center.y],"radius":radius,"road_layer":event.layer,"roads":event.roads.keys(),"approaches":arms,
			"polygon":polygon,"control":control,"kind":"lane_transition" if lane_transition else "merge" if not merge.is_empty() else "draft","curbs":curbs}
		if continuous_bend:
			junction["kind"]="bend"
			junction["continuous_bend"]=true
			junction["bend_path"]=bend_path
			junction["curbs"]=curbs
		if not seam.is_empty():
			junction["road_end_join"]=true
			junction["road_end_halves"]=seam.halves
			junction["shared_seam"]=seam.seam
		if track_access:junction["track_access"]=true
		if minor:junction["street_access"]=true
		if bool(event.alley_access):
			junction["alley_access"]=true
			junction["kind"]="alley_access"
		if square:junction["corner_style"]="square"
		if int(event.layer)!=0:junction["road_layer"]=int(event.layer)
		junction.merge(merge)
		if Corners.eligible(junction):
			var ordered:=arms.duplicate()
			ordered.sort_custom(func(a: Dictionary,b: Dictionary)->bool:
				return (_point(a.p)-center).angle()<(_point(b.p)-center).angle())
			var descriptor:=junction.duplicate()
			descriptor.approaches=ordered
			descriptor.radius=radius+2.0
			var compact:=Corners.compact(descriptor)
			if compact.is_empty():compact=Corners.track_union(descriptor,roads)
			if not compact.is_empty():
				junction.approaches=ordered
				junction.merge(compact,true)
		Corners.apply_visual_curbs(junction,roads)
		junctions.append(junction)
	for road in roads:road.erase("_stations")
	Corners.apply_connected_surfaces({"roads":roads,"junctions":junctions})
	return junctions


## Same tangent-intersection quadratic as the production junction baker.
## Mouth endpoints are kept exact; only the intervening curb is rounded.
static func _mouth_polygon(arms: Array,center: Vector2,square: bool) -> Dictionary:
	var ordered:=arms.duplicate()
	ordered.sort_custom(func(a: Dictionary,b: Dictionary)->bool:
		return (_point(a.p)-center).angle()<(_point(b.p)-center).angle())
	var polygon: Array=[]
	var curbs: Array=[]
	for i in ordered.size():
		var a: Dictionary=ordered[i]
		var b: Dictionary=ordered[(i+1)%ordered.size()]
		var da:=_point(a.direction)
		var db:=_point(b.direction)
		var na:=Vector2(-da.y,da.x)*float(a.width)*.5
		var nb:=Vector2(-db.y,db.x)*float(b.width)*.5
		var first:=_point(a.p)+na
		var last:=_point(b.p)-nb
		var right:=_point(a.p)-na
		polygon.append([right.x,right.y])
		var curve: Array=[]
		var det:=da.cross(db)
		if absf(det)>.08:
			var handle:=first+da*((last-first).cross(db)/det)
			if handle.distance_to(center)>maxf(55.0,maxf(float(a.width),float(b.width))*1.5+18.0):handle=first.lerp(last,.5)
			if square:
				for p in [first,handle,last]:curve.append([p.x,p.y])
			else:
				var steps:=clampi(ceili(first.distance_to(handle)+handle.distance_to(last)),12,48)
				for j in range(steps+1):
					var t:=float(j)/float(steps)
					var p:=first.lerp(handle,t).lerp(handle.lerp(last,t),t)
					curve.append([p.x,p.y])
		else:curve=[[first.x,first.y],[last.x,last.y]]
		polygon.append_array(curve)
		curbs.append(curve)
	var vertices:=PackedVector2Array()
	for raw in polygon:
		var p:=_point(raw)
		if vertices.is_empty() or p.distance_to(vertices[-1])>.001:vertices.append(p)
	if vertices.size()>1 and vertices[0].distance_to(vertices[-1])<.001:vertices.remove_at(vertices.size()-1)
	if vertices.size()<3 or Geometry2D.triangulate_polygon(vertices).is_empty():return {}
	polygon.clear()
	for p in vertices:polygon.append([p.x,p.y])
	return {"polygon":polygon,"curbs":curbs}
