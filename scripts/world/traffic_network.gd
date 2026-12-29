extends RefCounted
## Streaming-friendly directional road graph for world traffic.
## One directed lane edge per road segment between real junction arms.
## Internal turn links are cubic splines, never straight shortcuts through
## painted intersections. Skips dirt/gravel and racing-track roads.
const PPM := 20.0
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const SPEEDS := {"local": 36.0, "arterial": 51.0, "highway": 82.0,
	"rural": 60.0, "mountain": 34.0, "alley": 20.0, "onramp": 50.0}
const CELL_M := 192.0
var edges: Array[Dictionary] = []
var candidate_grid: Dictionary = {}
var source_road_count := 0
var connector_count := 0
var turnaround_count:=0
var rejected_connector_count:=0
var junction_geometry: Dictionary={}
var road_geometry: Dictionary={}
var _include_alley_access:=false


func _raw_point(p: Array) -> Vector2:
	return Vector2(float(p[0]),float(p[1]))


func _position(points: PackedVector2Array, stations: PackedFloat64Array, s: float) -> Vector2:
	var target := clampf(s,0.0,stations[stations.size()-1])
	var low := 0
	var high := stations.size()-1
	while high-low > 1:
		var mid := (low+high)/2
		if stations[mid] < target:
			low=mid
		else:
			high=mid
	var d := maxf(stations[high]-stations[low],0.0001)
	return points[low].lerp(points[high],clampf((target-stations[low])/d,0.0,1.0))


func _add_edge(info: Dictionary) -> int:
	var id := edges.size()
	info["id"]=id
	info["next"]=Array()
	var distances := PackedFloat64Array([0.0])
	var path: PackedVector2Array = info.points
	# Conservative immutable bounds for exact route access broad-phase.
	# Store with the edge so graph rebuilds and copies cannot retain stale bounds.
	var min_point:Vector2=path[0] if not path.is_empty() else Vector2.INF
	var max_point:Vector2=min_point
	for i in range(1,path.size()):
		distances.append(distances[distances.size()-1]+path[i-1].distance_to(path[i]))
		min_point=min_point.min(path[i]);max_point=max_point.max(path[i])
	info["route_bounds_min"]=min_point
	info["route_bounds_max"]=max_point
	info["stations"]=distances
	info["length_px"]=float(distances[distances.size()-1])
	var caps:=PackedFloat64Array()
	for i in path.size():
		var cap:=float(info.speed_px)
		if i>0 and i<path.size()-1:
			var a: Vector2=path[i]-path[i-1]
			var b: Vector2=path[i+1]-path[i]
			var denominator:=a.length()*b.length()*(a+b).length()
			var curvature:=2*absf(a.cross(b))/maxf(.001,denominator)
			if curvature>.000001:
				# Comfort grip and yaw limits derive from the actual lane bend.
				cap=minf(cap,minf(sqrt(3.4*PPM/curvature),1.25/curvature))
		caps.append(cap)
	info["curve_caps"]=caps
	edges.append(info)
	return id


func _lane_path(points: PackedVector2Array, stations: PackedFloat64Array,
		begin_m: float, end_m: float, direction: int, offset_m: float) -> PackedVector2Array:
	var base:=Lanes.slice_path(Lanes.offset_path(points,offset_m),stations,begin_m,end_m)
	if direction < 0:
		base.reverse()
	for i in base.size():base[i]*=PPM
	return base


func _road_cuts(data: Dictionary, road: Dictionary, road_id: int, total: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = [
		{"station":0.0,"junction":-1,"side":0,"node":str(road.start)},
		{"station":total,"junction":-1,"side":0,"node":str(road.end)}
	]
	for j in data.junctions.size():
		# A junction mouth owns the whole road end, including the centre node.
		# Leaving the centre as a second endpoint built short lanes INSIDE the
		# junction, then connected them again: turns cut diagonally over kerbs.
		var junction: Dictionary=data.junctions[j]
		if bool(junction.get("routing_merged",false)) or (bool(junction.get("alley_access",false)) and not _include_alley_access):continue
		var includes_road:=false
		for identity in junction.get("roads",[]):
			if int(identity)==road_id:includes_road=true;break
		if junction.has("p") and includes_road:
			for origin in junction.get("routing_origins",[junction]):
				if not origin.get("roads",[]).any(func(identity:Variant)->bool:return int(identity)==road_id):continue
				var center:=_raw_point(origin.p)
				for index in [0,1]:
					var endpoint: Array=road.points[0] if index==0 else road.points[-1]
					if _raw_point(endpoint).distance_to(center)<.5:
						result[index]["junction"]=j
						result[index]["node"]=""
		for arm in data.junctions[j].approaches:
			if int(arm.road)!=road_id:
				continue
			var s := clampf(float(arm.station),0.0,total)
			if s<1.0 or total-s<1.0:
				continue
			result.append({"station":s,"junction":j,"side":int(arm.side),
				"node":"","control":str(arm.control),"signal_slot":int(arm.get("signal_slot",-1)),
				"allowed_turns":arm.get("allowed_turns",junction.get("allowed_turns",["left","straight","right"])),"lane_turns":arm.get("lane_turns",{})})
	result.sort_custom(func(a: Dictionary,b: Dictionary)->bool:
		return float(a.station)<float(b.station))
	# Near-duplicate junction cuts can leave zero-length lanes. Keep one
	# representative and let the junction connector do the turning.
	var clean: Array[Dictionary] = []
	for cut in result:
		if not clean.is_empty() and absf(float(cut.station)-float(clean[-1].station))<0.8:
			if int(cut.junction)>=0:
				clean[clean.size()-1]=cut
		else:
			clean.append(cut)
	return clean


## Explicit per-road overrides apply only to ambient traffic (including patrols).
## Navigation and police pursuits retain their existing routing rules.
static func ambient_allowed(road: Dictionary) -> bool:
	var kind:=str(road.get("kind","local"))
	if kind=="railway":return false
	if road.has("traffic_enabled"):return bool(road.traffic_enabled)
	return SPEEDS.has(kind) and kind!="alley" and str(road.get("surface","ASPHALT")) not in ["GRAVEL","DIRT","SAND"]

## The compiler keeps separate access polygons for drawing. When two same
## ground-level alley mouths overlap on a through road, their station cuts
## cannot form two independent directed junctions: the tiny intervening span
## is dropped and the through lane is severed. Coalesce only their routing
## domain, retain original indices and all exterior arms, and fit every
## connector against the original pavement (not a convex hull).
func _access_intervals(junction:Dictionary,roads:Array)->Dictionary:
	var result:Dictionary={}
	for arm in junction.get("approaches",[]):
		var id:=int(arm.road)
		if str(roads[id].kind)=="alley":continue
		if not result.has(id):result[id]={}
		var side:=int(arm.side)
		var station:=float(arm.station)
		if not result[id].has(side):result[id][side]=station
		else:result[id][side]=minf(float(result[id][side]),station) if side<0 else maxf(float(result[id][side]),station)
	return result

func _access_overlap(a:Dictionary,b:Dictionary,roads:Array)->bool:
	var first:=_access_intervals(a,roads);var second:=_access_intervals(b,roads)
	for id in first:
		if not second.has(id) or not first[id].has(-1) or not first[id].has(1) or not second[id].has(-1) or not second[id].has(1):continue
		if maxf(float(first[id][-1]),float(second[id][-1]))<=minf(float(first[id][1]),float(second[id][1])):return true
	return false

func _routing_access_domains(data:Dictionary)->Dictionary:
	var result:=data.duplicate()
	var junctions:Array=data.junctions.duplicate()
	var access:Array[int]=[]
	for i in junctions.size():
		var j:Dictionary=junctions[i]
		if bool(j.get("alley_access",false)) and int(j.get("layer",0))==0 and str(j.get("control",""))=="priority" and not bool(j.get("authored_control",false)):access.append(i)
	for i in access:
		var a:Dictionary=junctions[i]
		if bool(a.get("routing_merged",false)):continue
		var origins:Array=[a]
		var combined:Dictionary=a.duplicate(true)
		var changed:=true
		while changed:
			changed=false
			for k in access:
				if k==i or bool(junctions[k].get("routing_merged",false)):continue
				var other:Dictionary=junctions[k]
				if not _access_overlap(combined,other,data.roads):continue
				# Coincident access branches share the same physical asphalt;
				# do not combine distinct access controls or grade-separated paths.
				origins.append(other)
				for id in other.roads:
					if id not in combined.roads:combined.roads.append(id)
				for arm in other.approaches:
					var replaced:=false
					for index in combined.approaches.size():
						var existing:Dictionary=combined.approaches[index]
						if int(existing.road)!=int(arm.road) or int(existing.side)!=int(arm.side):continue
						if (float(arm.station)-float(existing.station))*float(arm.side)>0:combined.approaches[index]=arm.duplicate(true)
						replaced=true;break
					if not replaced:combined.approaches.append(arm.duplicate(true))
				junctions[k]={"routing_merged":true,"roads":[],"approaches":[]}
				changed=true
		if origins.size()>1:
			combined["routing_origins"]=origins
			junctions[i]=combined
	result["junctions"]=junctions
	return result

## Ambient traffic excludes alleys by default. Player navigation and police routes may use them.
func build(data: Dictionary, for_navigation: bool=false, for_police: bool=false, for_racing: bool=false) -> void:
	_include_alley_access=for_navigation or for_police
	if _include_alley_access:data=_routing_access_domains(data)
	edges.clear()
	candidate_grid.clear()
	connector_count=0
	turnaround_count=0
	rejected_connector_count=0
	junction_geometry.clear();road_geometry.clear()
	source_road_count=data.roads.size()
	for i in data.roads.size():
		var path:=PackedVector2Array()
		for p in data.roads[i].points:path.append(_raw_point(p)*PPM)
		road_geometry[i]={"points":path,"half_width":float(data.roads[i].width)*PPM*.5}
	for i in data.junctions.size():
		var junction: Dictionary=data.junctions[i]
		if not junction.has("polygon"):continue
		var polygon:=PackedVector2Array()
		for p in junction.polygon:polygon.append(_raw_point(p)*PPM)
		var polygons:Array=[polygon]
		if junction.has("routing_origins"):
			polygons.clear()
			for origin in junction.routing_origins:
				var physical:=PackedVector2Array()
				for p in origin.polygon:physical.append(_raw_point(p)*PPM)
				polygons.append(physical)
		var segments: Array=[]
		var center:=_raw_point(junction.get("p",[0,0]))*PPM
		var radius:=0.0
		for physical in polygons:
			for p in physical:radius=maxf(radius,center.distance_to(p))
		for identity in junction.get("roads",[]):
			var road: Dictionary=road_geometry[int(identity)]
			for k in range(1,road.points.size()):
				var a: Vector2=road.points[k-1];var b: Vector2=road.points[k]
				if center.distance_to(Geometry2D.get_closest_point_to_segment(center,a,b))<=radius+road.half_width+PPM*3:
					segments.append({"a":a,"b":b,"half_width":road.half_width})
		junction_geometry[i]={"polygon":polygon,"polygons":polygons,"segments":segments,
			"ramp_road":int(junction.get("ramp_road",-1)),"main_road":int(junction.get("main_road",-1)),
			"merge_side":int(junction.get("merge_side",0)), "through_road":int(junction.get("through_road",junction.get("main_road",-1))),
			"through_side":int(junction.get("through_side",-int(junction.get("merge_side",0)))),
			"allowed_turns":junction.get("allowed_turns",["left","straight","right"]),"signal_count":int(junction.get("signal_count",0)),
			"authored_control":bool(junction.get("authored_control",false)),
			"continuous_bend":bool(junction.get("continuous_bend",false)),
			"street_access":bool(junction.get("street_access",false)),"tunnel_continuation":bool(junction.get("tunnel_continuation",false))}
	# Count physical road ends, including roads excluded from ambient routing.
	# A shared endpoint is not a cul-de-sac just because its other road is filtered.
	var endpoint_counts: Dictionary={}
	var endpoint_cells: Dictionary={}
	for road in data.roads:
		if road.points.size()<2:continue
		for end in [0,1]:
			var name: String=str(road.start if end==0 else road.end)
			if not name.is_empty():endpoint_counts[name]=int(endpoint_counts.get(name,0))+1
			var at:=_raw_point(road.points[0] if end==0 else road.points[-1])
			var cell:=Vector2i((at/.5).floor())
			if not endpoint_cells.has(cell):endpoint_cells[cell]=[]
			endpoint_cells[cell].append(at)
	var turnarounds: Dictionary={}
	var incoming: Dictionary = {}
	var outgoing: Dictionary = {}
	var incoming_ends: Dictionary = {}
	var outgoing_ends: Dictionary = {}
	for road_id in data.roads.size():
		var road: Dictionary = data.roads[road_id]
		var kind := str(road.kind)
		if kind=="railway":continue
		if not for_navigation and not for_police:
			if not ambient_allowed(road):continue
		else:
			if not SPEEDS.has(kind) and not (for_navigation and kind in ["driveway","track","gravel"]):continue
			if not for_navigation and str(road.get("surface","ASPHALT")) in ["GRAVEL","DIRT","SAND"]:continue
		var raw: Array = road.points
		if raw.size()<2:
			continue
		var points := PackedVector2Array()
		var stations := PackedFloat64Array()
		for p in raw:
			var point := _raw_point(p)
			if not points.is_empty() and point.distance_to(points[points.size()-1])<0.2:
				continue
			stations.append(0.0 if stations.is_empty() else
				stations[stations.size()-1]+points[points.size()-1].distance_to(point))
			points.append(point)
		if points.size()<2:
			continue
		var total := float(stations[stations.size()-1])
		var cuts := _road_cuts(data,road,road_id,total)
		var layout:=Lanes.layout(road)
		var forward_count:=int(layout.forward)
		var reverse_count:=int(layout.reverse)
		# Reserve enough straight pavement BEFORE the physical end for a
		# continuous, tangent-matched U-turn and the full car footprint.
		if not for_navigation and not for_police and forward_count>0 and reverse_count>0 and kind!="onramp" and not road.has("elevation") and float(layout.width)>=2.25:
			var inset:=float(road.width)*.5+3.0
			for end in [0,1]:
				var index:=0 if end==0 else cuts.size()-1
				var cut: Dictionary=cuts[index]
				var endpoint: Vector2=points[0] if end==0 else points[-1]
				var name: String=str(cut.node)
				if int(cut.junction)>=0 or name.is_empty() or int(endpoint_counts.get(name,0))!=1:continue
				if not _isolated_endpoint(endpoint,endpoint_cells):continue
				var other: Dictionary=cuts[1] if end==0 else cuts[-2]
				if absf(float(other.station)-float(cut.station))<inset*2+8.0:continue
				var plan:=_turnaround_plan(road,points,stations,total,end==0,inset,forward_count,reverse_count)
				if plan.is_empty():continue
				cut["station"]=inset if end==0 else total-inset
				turnarounds[name]=plan
		for i in range(1,cuts.size()):
			var a: Dictionary = cuts[i-1]
			var b: Dictionary = cuts[i]
			var span := float(b.station)-float(a.station)
			if span<4.0 or (int(a.junction)>=0 and a.junction==b.junction):
				continue
			for direction in [1,-1]:
				var lane_count: int = forward_count if direction>0 else reverse_count
				for lane in lane_count:
					var offset_m:=Lanes.lane_offset(road,direction,lane)
					var path := _lane_path(points,stations,float(a.station),float(b.station),
						direction,offset_m)
					if path.size()<2:
						continue
					var start: Dictionary = a if direction>0 else b
					var ending: Dictionary = b if direction>0 else a
					var edge_id := _add_edge({
						"road":road_id,"direction":direction,"lane":lane,
						"lanes_in_direction":lane_count,"connector":false,
						"points":path,"speed_px":float(SPEEDS.get(kind,25.0))/3.6*PPM,
						"start_j":int(start.junction),"end_j":int(ending.junction),
						"start_side":int(start.side),"end_side":int(ending.side),
						"start_node":str(start.node),"end_node":str(ending.node),
						"control":str(ending.get("control","none")),"signal_slot":int(ending.get("signal_slot",-1)),
						"allowed_turns":ending.get("allowed_turns",["left","straight","right"]),"lane_turns":ending.get("lane_turns",{}),
						"kind":kind,"width_m":float(road.width),
						"grade_road":road.has("elevation"),
						"start_height_m":Elevation.height_at(road,float(start.station)/total),
						"end_height_m":Elevation.height_at(road,float(ending.station)/total)
					})
					if road.has("grade_smooth"):
						edges[edge_id]["grade_profile"]={"elevation":road.elevation,"grade_smooth":road.grade_smooth}
						edges[edge_id]["grade_from"]=float(start.station)/total
						edges[edge_id]["grade_to"]=float(ending.station)/total
					if int(ending.junction)>=0:
						var j_key := int(ending.junction)
						if not incoming.has(j_key):incoming[j_key]=[]
						incoming[j_key].append(edge_id)
					elif str(ending.node)!="":
						if not incoming_ends.has(ending.node):incoming_ends[ending.node]=[]
						incoming_ends[ending.node].append(edge_id)
					if int(start.junction)>=0:
						var j_key := int(start.junction)
						if not outgoing.has(j_key):outgoing[j_key]=[]
						outgoing[j_key].append(edge_id)
					elif str(start.node)!="":
						if not outgoing_ends.has(start.node):outgoing_ends[start.node]=[]
						outgoing_ends[start.node].append(edge_id)
					_index_candidate(edge_id)

	for junction in incoming:
		_link_turns(incoming[junction],outgoing.get(junction,[]),int(junction),
			str(data.junctions[int(junction)].control))
	for endpoint in incoming_ends:
		if outgoing_ends.has(endpoint):
			_link_turns(incoming_ends[endpoint],outgoing_ends[endpoint],-1,"none")
			if turnarounds.has(endpoint):_link_turnaround(incoming_ends[endpoint],outgoing_ends[endpoint],turnarounds[endpoint],str(endpoint))
	if for_racing:_link_stunt_gaps(data)
	_mark_through_routes()

# Only authored ramp props can bridge disconnected race lanes. Ordinary
# GPS, ambient traffic and police graphs never receive airborne links.
func _link_stunt_gaps(data: Dictionary) -> void:
	var base_count:=edges.size()
	var linked: Dictionary={}
	for ramp in data.get("jumps",[]):
		if not bool(ramp.get("object_ramp",false)):continue
		var lip:=_raw_point(ramp.p)*PPM
		var direction:=_raw_point(ramp.direction).normalized()
		var width:=float(ramp.width_m)*PPM
		for i in base_count:
			var source: Dictionary=edges[i]
			if bool(source.connector) or absf(float(source.end_height_m))>.1:continue
			var end: Vector2=source.points[-1]
			var tangent: Vector2=(end-source.points[-2]).normalized()
			var approach:=lip-end
			if tangent.dot(direction)<.97 or absf(approach.cross(direction))>width*.5 or absf(approach.dot(direction))>float(ramp.length_m)*PPM+PPM*3:continue
			var best:=-1
			var best_distance:=INF
			for j in base_count:
				var target: Dictionary=edges[j]
				if bool(target.connector) or int(target.road)==int(source.road) or absf(float(target.start_height_m))>.1:continue
				var start: Vector2=target.points[0]
				var landing_tangent: Vector2=(target.points[1]-start).normalized()
				var gap:=start-lip
				var distance:=gap.dot(direction)/PPM
				if distance<3.0 or distance>62.0 or landing_tangent.dot(direction)<.97 or absf(gap.cross(direction))>width*.5:continue
				if (start-end).dot(direction)<=0.0 or distance>=best_distance:continue
				best=j;best_distance=distance
			if best<0 or linked.has(Vector2i(i,best)):continue
			var target: Dictionary=edges[best]
			var path:=PackedVector2Array([end,lip,target.points[0]])
			# Skip a repeated point at the lip.
			if end.distance_to(lip)<.1:path.remove_at(0)
			var id:=_add_edge({"road":source.road,"direction":source.direction,"lane":source.lane,
				"connector":true,"points":path,"speed_px":PPM*26.0,
				"grade_road":false,"start_height_m":0.0,"end_height_m":0.0,
				"kind":"connector","turn":"straight","stunt_jump":true})
			edges[id].next=[best]
			source.next.append(id)
			linked[Vector2i(i,best)]=true
			connector_count+=1

func _isolated_endpoint(at: Vector2,cells: Dictionary) -> bool:
	var cell:=Vector2i((at/.5).floor())
	var count:=0
	for x in range(cell.x-1,cell.x+2):
		for y in range(cell.y-1,cell.y+2):
			for other in cells.get(Vector2i(x,y),[]):
				if at.distance_to(other)<.5:count+=1
	return count==1


func _turnaround_plan(road: Dictionary,points: PackedVector2Array,stations: PackedFloat64Array,total: float,first: bool,inset: float,forward: int,reverse: int) -> Dictionary:
	var endpoint: Vector2=points[0] if first else points[-1]
	var station:=inset if first else total-inset
	var middle:=_position(points,stations,station)
	var outward: Vector2=(endpoint-middle).normalized()
	if middle.distance_to(endpoint)<inset-.15:return {}
	# Restrict the maneuver to a straight, rectangular terminal road strip.
	# This also avoids squeezing turns onto tight hairpins or narrow ramps.
	var inner_station:=station+4.0 if first else station-4.0
	var inner:=_position(points,stations,inner_station)
	if (middle-inner).normalized().dot(outward)<.995:return {}
	var check_path:=Lanes.slice_path(points,stations,0.0 if first else inner_station,inner_station if first else total)
	for p in check_path:
		if absf((p-endpoint).cross(outward))>.08:return {}
	var direction: int=-1 if first else 1
	var incoming_count:=reverse if first else forward
	var outgoing_count:=forward if first else reverse
	var paths: Dictionary={}
	for lane in incoming_count:
		var receiver:=mini(lane,outgoing_count-1)
		var a:=_position(Lanes.offset_path(points,Lanes.lane_offset(road,direction,lane)),stations,station)*PPM
		var b:=_position(Lanes.offset_path(points,Lanes.lane_offset(road,-direction,receiver)),stations,station)*PPM
		var separation:=a.distance_to(b)
		if separation<PPM*2.8:return {}
		# A cubic semicircle approximation has parallel opposing tangents.
		var handle:=separation*2.0/3.0
		var c0:=a+outward*handle
		var c1:=b+outward*handle
		var path:=PackedVector2Array()
		for step in range(33):
			var t:=float(step)/32.0
			var u:=1.0-t
			path.append(a*u*u*u+c0*3*u*u*t+c1*3*u*t*t+b*t*t*t)
		# Check a conservative car rectangle (5.4m x 2.1m) at every
		# sample. Keep the whole car inside the actual flat-ended pavement.
		for i in path.size():
			var tangent: Vector2=(path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]).normalized()
			var side:=tangent.orthogonal()
			for longitudinal in [-2.7,2.7]:
				for lateral in [-1.05,1.05]:
					var corner: Vector2=path[i]/PPM+tangent*float(longitudinal)+side*float(lateral)
					var delta:=corner-endpoint
					if delta.dot(outward)>.01 or delta.dot(outward)<-inset-4.0 or absf(delta.cross(outward))>float(road.width)*.5-.05:return {}
		paths[lane]={"points":path,"receiver":receiver}
	return paths


func _link_turnaround(from_ids: Array,to_ids: Array,plan: Dictionary,key: String) -> void:
	for from_id in from_ids:
		var source: Dictionary=edges[int(from_id)]
		if not source.next.is_empty() or not plan.has(int(source.lane)):continue
		var spec: Dictionary=plan[int(source.lane)]
		for to_id in to_ids:
			var target: Dictionary=edges[int(to_id)]
			if int(target.road)!=int(source.road) or int(target.direction)==int(source.direction) or int(target.lane)!=int(spec.receiver):continue
			var path: PackedVector2Array=spec.points
			if path[0].distance_to(source.points[-1])>.15 or path[-1].distance_to(target.points[0])>.15:continue
			var id:=_add_edge({"road":source.road,"direction":source.direction,"lane":source.lane,
				"lanes_in_direction":source.lanes_in_direction,"connector":true,"points":path,
				"speed_px":PPM*2.0,"start_j":-1,"end_j":-1,"start_side":0,"end_side":0,
				"start_node":"","end_node":"","control":"none","junction_control":"dead_end",
				"signal_slot":-1,"signal_count":0,"kind":"connector","turn":"u_turn",
				"target_lane":int(to_id),"turnaround_key":key,"lane_transition":false,
				"grade_road":false,"start_height_m":source.end_height_m,"end_height_m":target.start_height_m})
			edges[id].next=[int(to_id)]
			source.next.append(id)
			connector_count+=1
			turnaround_count+=1
			break


func _mark_through_routes() -> void:
	# Keep genuinely terminal lanes for inspection/recovery. Eligible dead
	# ends now lead back to the opposing lane; unsafe branches remain excluded.
	var parents: Dictionary={};var remaining: Array[int]=[];var dead: Array[int]=[]
	for edge in edges:
		remaining.append(edge.next.size())
		edge["through_route"]=true
		if edge.next.is_empty():dead.append(int(edge.id))
		for next in edge.next:
			if not parents.has(int(next)):parents[int(next)]=[]
			parents[int(next)].append(int(edge.id))
	while not dead.is_empty():
		var id: int=dead.pop_back()
		edges[id].through_route=false
		for prior in parents.get(id,[]):
			remaining[int(prior)]-=1
			if remaining[int(prior)]==0:dead.append(int(prior))


func _index_candidate(id: int) -> void:
	var edge: Dictionary = edges[id]
	var length_px := float(edge.length_px)
	if length_px<PPM*24:
		return
	var steps := maxi(1,ceili(length_px/(CELL_M*0.65*PPM)))
	for i in range(steps+1):
		var location: Vector2 = point_on_edge(id,length_px*float(i)/float(steps)).position
		var cell := Vector2i((location/(CELL_M*PPM)).floor())
		var key := "%d,%d" % [cell.x,cell.y]
		if not candidate_grid.has(key):
			candidate_grid[key]=[]
		if not candidate_grid[key].has(id):
			candidate_grid[key].append(id)


func _turn_kind(from: Dictionary,into: Dictionary) -> String:
	var p: PackedVector2Array=from.points
	var q: PackedVector2Array=into.points
	var approach := (p[p.size()-1]-p[p.size()-2]).normalized()
	var exit := (q[1]-q[0]).normalized()
	var bend := approach.cross(exit)
	var dot := approach.dot(exit)
	if dot < -0.82:
		return "u_turn"
	if bend>0.25:
		return "right"
	if bend< -0.25:
		return "left"
	return "straight"


func _link_turns(from_ids: Array,to_ids: Array,junction: int,control: String) -> void:
	for from_id in from_ids:
		var source: Dictionary = edges[int(from_id)]
		for to_id in to_ids:
			var target: Dictionary = edges[int(to_id)]
			# Named endpoints are shared in XY by old archives and authoring
			# tools. Only roads meeting on the same layer can continue there.
			if junction<0 and absf(float(source.end_height_m)-float(target.start_height_m))>.01:
				continue
			if junction>=0 and int(source.road)==int(target.road) and int(source.end_side)==int(target.start_side):
				continue
			if int(source.road)==int(target.road) and int(source.direction)!=int(target.direction):
				continue
			var turn := _turn_kind(source,target)
			if turn=="u_turn":
				continue
			var first_lane := int(source.lane)
			if junction>=0:
				if turn not in source.get("allowed_turns",["left","straight","right"]):continue
				if turn not in source.get("lane_turns",{}).get(str(first_lane),["left","straight","right"]):continue
			var first_count := int(source.lanes_in_direction)
			var target_lane := int(target.lane)
			var target_count := int(target.lanes_in_direction)
			var is_merge := control=="merge"
			var is_transition := control=="lane_transition"
			var is_bend := bool(junction_geometry.get(junction,{}).get("continuous_bend",false))
			if is_bend and (int(source.road)==int(target.road) or target_lane!=mini(first_lane,target_count-1)):continue
			if is_transition:
				# Lane zero is the median-side lane in either direction.
				# Keep surviving lanes continuous and taper only the outside
				# lanes. On expansion the former outside lane can branch into
				# new lanes; on contraction excess lanes join the last survivor.
				if int(source.road)==int(target.road) or turn!="straight":continue
				var primary:=mini(first_lane,target_count-1)
				if target_lane!=primary and not (target_count>first_count and first_lane==first_count-1 and target_lane>=first_lane):continue
			if is_merge:
				var geometry: Dictionary = junction_geometry.get(junction,{})
				var ramp_id := int(geometry.get("ramp_road",-1))
				var main_id := int(geometry.get("main_road",-1))
				if int(source.road)==ramp_id:
					if int(target.road)!=main_id or int(target.start_side)!=int(geometry.get("merge_side",0)) or target_lane!=target_count-1:
						continue
				else:
					var other_id := int(geometry.get("through_road",main_id))
					var merge_side := int(geometry.get("merge_side",0))
					var other_side := int(geometry.get("through_side",0))
					var forward := int(source.road)==other_id and int(source.end_side)==other_side and int(target.road)==main_id and int(target.start_side)==merge_side
					var reverse := int(source.road)==main_id and int(source.end_side)==merge_side and int(target.road)==other_id and int(target.start_side)==other_side
					if not (forward or reverse) or target_lane!=mini(first_lane,target_count-1):
						continue
			# The outside lane turns right, inside lane turns left; a single
			# lane accepts all legal approaches.
			if not is_merge and not is_transition and not is_bend and turn=="left" and (first_lane!=0 or target_lane!=0):
				continue
			if not is_merge and not is_transition and not is_bend and turn=="right" and (first_lane!=first_count-1 or target_lane!=target_count-1):
				continue
			if not is_merge and not is_transition and not is_bend and turn=="straight" and target_lane!=mini(first_lane,target_count-1):
				continue
			var from_path: PackedVector2Array=source.points
			var to_path: PackedVector2Array=target.points
			var p0 := from_path[from_path.size()-1]
			var p1 := to_path[0]
			if junction<0 and p0.distance_to(p1)>PPM*(float(source.width_m)+float(target.width_m)):
				continue # A stale shared node name must never create an off-road shortcut.
			var t0 := (p0-from_path[from_path.size()-2]).normalized()
			var t1 := (to_path[1]-p1).normalized()
			if p0.distance_to(p1)<.1 and t0.dot(t1)>.98 and not is_transition and not bool(junction_geometry.get(junction,{}).get("authored_control",false)):
				# Coincident continuations need no artificial cubic loop.
				edges[int(from_id)]["next"].append(int(to_id))
				continue
			var path:=_fit_turn(p0,p1,t0,t1,junction)
			if path.is_empty():
				rejected_connector_count+=1
				continue
			var portal_continuation := bool(junction_geometry.get(junction,{}).get("tunnel_continuation",false)) and turn=="straight"
			var approach_control := str(source.control) if junction>=0 and not portal_continuation else "none"
			if is_transition and not portal_continuation:approach_control="yield" if first_lane>=target_count else "none"
			var mainline := bool(junction_geometry.get(junction,{}).get("street_access",false)) and approach_control=="none" and turn=="straight"
			var turn_kph := 90.0 if is_transition or mainline else 50.0 if is_merge else (17.0 if turn in ["left","right"] else 29.0)
			var id := _add_edge({
				"road":int(source.road),"direction":int(source.direction),"lane":first_lane,
				"lanes_in_direction":first_count,"connector":true,
				"points":path,"speed_px":minf(minf(float(source.speed_px),float(target.speed_px)),turn_kph/3.6*PPM),
				"start_j":junction,"end_j":junction,"start_side":int(source.end_side),
				"end_side":int(target.start_side),"start_node":"","end_node":"",
				"control":approach_control,"junction_control":control,
				"signal_slot":-1 if is_transition or portal_continuation else int(source.get("signal_slot",-1)),"signal_count":0 if is_transition or portal_continuation else int(junction_geometry.get(junction,{}).get("signal_count",0)),
				"kind":"connector","turn":turn,"target_lane":int(to_id),"lane_transition":is_transition or portal_continuation or is_bend,
				"grade_road":bool(source.grade_road) or bool(target.grade_road),
				"start_height_m":source.end_height_m,"end_height_m":target.start_height_m
			})
			edges[id]["next"]=[int(to_id)]
			edges[int(from_id)]["next"].append(id)
			connector_count+=1

func _paved(point: Vector2, domain: Dictionary) -> bool:
	for polygon in domain.get("polygons",[domain.polygon]):
		if Geometry2D.is_point_in_polygon(point,polygon):return true
	for segment in domain.segments:
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point,segment.a,segment.b))<=float(segment.half_width)+.5:return true
	return false

func _turn_fits(path: PackedVector2Array, domain: Dictionary) -> bool:
	for i in range(1,path.size()):
		var a:=path[i-1];var b:=path[i]
		var side:=Vector2(-(b-a).y,(b-a).x).normalized()*PPM*.98
		var steps:=maxi(1,ceili(a.distance_to(b)/PPM))
		for step in range(steps+1):
			var point:=a.lerp(b,float(step)/steps)
			if not _paved(point,domain) or not _paved(point+side,domain) or not _paved(point-side,domain):return false
	return true

func _fit_turn(p0: Vector2,p1: Vector2,t0: Vector2,t1: Vector2,junction: int) -> PackedVector2Array:
	var domain: Dictionary=junction_geometry.get(junction,{})
	for scale in [.45,.6,.8,.3,.15,.05]:
		var handle:=clampf(p0.distance_to(p1)*float(scale),PPM*.1,PPM*18)
		var c0:=p0+t0*handle;var c1:=p1-t1*handle
		var path:=PackedVector2Array()
		var steps:=maxi(24,ceili(p0.distance_to(p1)/(PPM*1.5)))
		for i in range(steps+1):
			var t:=float(i)/steps
			path.append(p0*pow(1-t,3)+c0*3*pow(1-t,2)*t+c1*3*(1-t)*t*t+p1*t*t*t)
		if domain.is_empty() or _turn_fits(path,domain):return path
	return PackedVector2Array()


func point_on_edge(edge_id: int, progress_px: float) -> Dictionary:
	var edge: Dictionary=edges[edge_id]
	var stations: PackedFloat64Array=edge.stations
	var points: PackedVector2Array=edge.points
	var offset := clampf(progress_px,0.0,float(edge.length_px))
	var low := 0
	var high := stations.size()-1
	while high-low>1:
		var middle := (low+high)/2
		if stations[middle] < offset:
			low=middle
		else:
			high=middle
	var delta := maxf(float(stations[high]-stations[low]),0.0001)
	var t := clampf((offset-stations[low])/delta,0.0,1.0)
	var p := points[low].lerp(points[high],t)
	# Blend adjacent route segments over a short travel interval. The old
	# per-segment tangent jumped visibly at every connector control point.
	var before: Vector2 = _position(points, stations, offset - PPM * 1.6)
	var after: Vector2 = _position(points, stations, offset + PPM * 1.6)
	var tangent := (after - before).normalized()
	if tangent.length_squared() < 0.1:
		tangent = (points[high] - points[low]).normalized()
	var height_m := Elevation.edge_height_at(edge,offset)
	return {"position":p,"tangent":tangent,"angle":tangent.angle()+PI*0.5,
		"height_m":height_m,"road_layer":Elevation.layer_for_height(height_m)}


func curve_speed_limit(edge_id: int, progress_px: float, desired_px: float) -> float:
	var edge: Dictionary=edges[edge_id]
	var caps: PackedFloat64Array=edge.get("curve_caps",PackedFloat64Array())
	var stations: PackedFloat64Array=edge.stations
	var horizon:=maxf(PPM*12,desired_px*desired_px/(2*PPM*5.5)+PPM*5)
	var limit:=desired_px
	for i in range(stations.bsearch(progress_px-PPM*2),caps.size()):
		var ahead:=float(stations[i])-progress_px
		if ahead < -PPM*2:continue
		if ahead > horizon:break
		limit=minf(limit,sqrt(caps[i]*caps[i]+2*PPM*5.5*maxf(0,ahead-PPM*3)))
	return limit


func nearby_edges(position_px: Vector2,range_m := 350.0) -> Array[int]:
	var radius_cells := maxi(1,ceili(range_m/CELL_M))
	var center := Vector2i((position_px/(CELL_M*PPM)).floor())
	var found := {}
	for x in range(center.x-radius_cells,center.x+radius_cells+1):
		for y in range(center.y-radius_cells,center.y+radius_cells+1):
			var key := "%d,%d" % [x,y]
			for id in candidate_grid.get(key,[]):
				found[int(id)]=true
	var result: Array[int]=[]
	for id in found:
		result.append(int(id))
	return result


## Select a legal, forward-direction lane around a displaced traffic car.
## Nearest point + forward lookahead is computed on the baked directed graph,
## so recovery also works after crossing a junction or leaving the current
## road entirely. The vehicle physically steers to the lane, never teleports.
func recovery_target(position_px: Vector2, travel_heading: Vector2,
		preferred_edge: int = -1, lookahead_px: float = PPM * 9.0, height_m: float = 0.0) -> Dictionary:
	var nearby: Array[int] = nearby_edges(position_px, 110.0)
	if preferred_edge >= 0 and preferred_edge < edges.size() and not nearby.has(preferred_edge):
		nearby.append(preferred_edge)
	var best_score := INF
	var best := {}
	var direction := travel_heading.normalized()
	for id in nearby:
		var edge: Dictionary = edges[id]
		if bool(edge.connector):
			continue
		var points: PackedVector2Array = edge.points
		var stations: PackedFloat64Array = edge.stations
		for i in range(1, points.size()):
			var a: Vector2 = points[i - 1]
			var b: Vector2 = points[i]
			var segment := b - a
			var len_sq := segment.length_squared()
			if len_sq < 0.01:
				continue
			var t := clampf((position_px - a).dot(segment) / len_sq, 0.0, 1.0)
			var p := a + segment * t
			var dist := position_px.distance_to(p)
			if dist > PPM * 55.0:
				continue
			var progress := float(stations[i-1])+sqrt(len_sq)*t
			if absf(Elevation.edge_height_at(edge,progress)-height_m) > 1.2:
				continue
			var tangent := segment.normalized()
			var facing := tangent.dot(direction)
			# Never turn around into oncoming traffic just to choose a
			# closer sample. A current-edge exception allows side impacts
			# to temporarily rotate the car without losing its lane ID.
			if facing < -0.25 and id != preferred_edge:
				continue
			var score := dist + (1.0 - facing) * PPM * 2.0
			if id == preferred_edge:
				score -= PPM * 4.0
			if score < best_score:
				best_score = score
				best = {"edge":id,"progress":progress,"distance_px":dist,
					"nearest":p,"heading":tangent}
	if best.is_empty():
		return {}
	var chosen: Dictionary = edges[int(best.edge)]
	best.lookahead = point_on_edge(int(best.edge),minf(
		float(chosen.length_px) - 1.0,float(best.progress) + lookahead_px)).position
	return best
