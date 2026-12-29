extends RefCounted
## Shortest directed road routes with exact partial first/last lane segments.
## Used by free-roam waypoints and data-authored street events.
const Elevation=preload("res://scripts/world/road_elevation.gd")
const PPM:=20.0
const MAX_ACCESS_M:=250.0
# Prefer nearby driveable access points, widening only if disconnected.
const LOCAL_ACCESS_MARGIN_M:=10.0
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
var network: RefCounted
var data: Dictionary

func setup(graph: RefCounted, archive: Dictionary) -> void:
	network=graph;data=archive

func road_anchor(name: String, piece: int, fraction: float) -> Vector2:
	var matches: Array=[]
	for road in data.roads:
		if str(road.name)==name:matches.append(road)
	if matches.is_empty():return Vector2.INF
	var road: Dictionary=matches[clampi(piece,0,matches.size()-1)]
	var points:=PackedVector2Array();var stations:=PackedFloat64Array([0.0])
	for p in road.points:
		var point:=Vector2(p[0],p[1])
		if not points.is_empty():stations.append(stations[-1]+points[-1].distance_to(point))
		points.append(point)
	return network._position(points,stations,stations[-1]*clampf(fraction,0,1))

## Lane elevation is monotone within a compiled edge (including the smooth
## ramp profile). Find the actual subinterval on the requested physical
## layer before projecting XY. A closest point on the other half of a
## ramp must not hide a nearby, valid access point on this layer.
func _layer_span(edge:Dictionary,road_layer:int)->Vector2:
	var length:=float(edge.length_px)
	var first:=Elevation.layer_for_height(Elevation.edge_height_at(edge,0.0))
	var last:=Elevation.layer_for_height(Elevation.edge_height_at(edge,length))
	if road_layer<mini(first,last) or road_layer>maxi(first,last):return Vector2.INF
	if first==last:return Vector2(0.0,length)
	var direction:=1 if last>first else -1
	var wanted:=road_layer*direction
	var lo:=0.0
	var hi:=length
	if first!=road_layer:
		var a:=0.0;var b:=length
		for iteration in 32:
			var middle:=(a+b)*.5
			if Elevation.layer_for_height(Elevation.edge_height_at(edge,middle))*direction<wanted:a=middle
			else:b=middle
		lo=minf(length,b+.02)
	if last!=road_layer:
		var a:=0.0;var b:=length
		for iteration in 32:
			var middle:=(a+b)*.5
			if Elevation.layer_for_height(Elevation.edge_height_at(edge,middle))*direction>wanted:b=middle
			else:a=middle
		hi=maxf(0.0,a-.02)
	return Vector2(lo,hi)

func _project_edge(edge:Dictionary,at:Vector2,road_layer:int,begin:float=0.0,end:float=INF)->Dictionary:
	var permitted:=_layer_span(edge,road_layer)
	if not permitted.is_finite():return {}
	var from:=maxf(permitted.x,begin)
	var to:=minf(permitted.y,end)
	if from>to:return {}
	var best:=INF;var progress:=0.0;var nearest:=Vector2.ZERO;var tangent:=Vector2.ZERO
	for i in range(1,edge.points.size()):
		var a:Vector2=edge.points[i-1];var b:Vector2=edge.points[i]
		var start_station:=float(edge.stations[i-1]);var end_station:=float(edge.stations[i])
		if end_station<from or start_station>to:continue
		var segment:=b-a
		var length:=end_station-start_station
		if segment.length_squared()<.0001 or length<=0.0:continue
		var lower:=clampf((from-start_station)/length,0,1)
		var upper:=clampf((to-start_station)/length,0,1)
		var t:=clampf((at-a).dot(segment)/segment.length_squared(),lower,upper)
		var p:=a+segment*t
		var distance:=at.distance_squared_to(p)
		if distance<best:
			best=distance;nearest=p;tangent=segment.normalized()
			progress=start_station+length*t
	if best==INF:return {}
	return {"progress":progress,"nearest":nearest,"tangent":tangent,"distance":sqrt(best)}

func _candidates(at: Vector2, heading: Vector2, road_name: String, road_layer: int, include_connectors:bool=false) -> Array[Dictionary]:
	var candidates:Array[Dictionary]=[]
	for edge in network.edges:
		if bool(edge.connector) and not include_connectors:continue
		if not road_name.is_empty() and str(data.roads[int(edge.road)].name)!=road_name:continue
		# The exact projection and sort remain authoritative. An AABB is
		# only rejected if even its nearest possible point cannot pass the
		# existing distance limit. Named non-connectors remain unlimited.
		# Legacy/synthetic graphs without cached bounds use the exact path.
		if (road_name.is_empty() or bool(edge.connector)) and edge.has("route_bounds_min") and edge.has("route_bounds_max"):
			var lo:Vector2=edge.route_bounds_min;var hi:Vector2=edge.route_bounds_max
			var radius:=PPM*(5.0 if bool(edge.connector) else MAX_ACCESS_M)+.125
			if lo.is_finite() and hi.is_finite() and (at.x<lo.x-radius or at.x>hi.x+radius or at.y<lo.y-radius or at.y>hi.y+radius):continue
		var projected:=_project_edge(edge,at,road_layer)
		if projected.is_empty():continue
		var distance:=float(projected.distance)
		if road_name.is_empty() and distance>PPM*MAX_ACCESS_M:continue
		# A junction connector is a legal partial route, not a far-away
		# candidate for teleporting to an intersection. Use only actual
		# local connector proximity for the player GPS.
		if bool(edge.connector) and distance>PPM*5.0:continue
		var facing:=0.0 if heading==Vector2.ZERO else heading.normalized().dot(Vector2(projected.tangent))
		candidates.append({"edge":int(edge.id),"progress":float(projected.progress),"nearest":projected.nearest,
			"distance":distance,"score":distance,"facing":facing})
	candidates.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		if float(a.distance)==float(b.distance):
			if float(a.facing)==float(b.facing):return int(a.edge)<int(b.edge)
			return float(a.facing)>float(b.facing)
		return float(a.distance)<float(b.distance))
	return candidates

func _local_candidates(candidates: Array[Dictionary],margin_m: float=LOCAL_ACCESS_MARGIN_M) -> Array[Dictionary]:
	var nearby: Array[Dictionary]=[]
	if candidates.is_empty():return nearby
	var radius:=float(candidates[0].distance)+margin_m*PPM
	for item in candidates:
		if float(item.distance)>radius:break
		nearby.append(item)
	return nearby

func _push(heap: Array, value: Array) -> void:
	heap.append(value)
	var index:=heap.size()-1
	while index>0:
		var parent: int=(index-1)/2
		if float(heap[parent][0])<=float(value[0]):break
		heap[index]=heap[parent];index=parent
	heap[index]=value

func _pop(heap: Array) -> Array:
	var first: Array=heap[0];var last: Array=heap.pop_back()
	if not heap.is_empty():
		var index:=0
		while index*2+1<heap.size():
			var child:=index*2+1
			if child+1<heap.size() and float(heap[child+1][0])<float(heap[child][0]):child+=1
			if float(last[0])<=float(heap[child][0]):break
			heap[index]=heap[child];index=child
		heap[index]=last
	return first

func plan(from_m: Vector2, target_m: Vector2, heading:=Vector2.ZERO,
		start_road: String="",finish_road: String="", start_layer: int=0, finish_layer: int=0) -> Dictionary:
	if network==null or not from_m.is_finite() or not target_m.is_finite():return {}
	var starts:=_candidates(from_m*PPM,heading,start_road,start_layer)
	var goals:=_candidates(target_m*PPM,Vector2.ZERO,finish_road,finish_layer)
	if starts.is_empty() or goals.is_empty():return {}
	# Keep both endpoints close to the real nearby road system so the GPS
	# cannot choose a huge off-road jump as a shortcut. If that neighborhood
	# is isolated, expand to any legal connection within the access radius.
	var local_goals:=_local_candidates(goals)
	var direct:=_shortest(_local_candidates(starts),local_goals)
	if not direct.is_empty():return direct
	# A disconnected neighborhood may require another nearby entry road.
	# Do NOT widen access all the way to 250 m: otherwise the solver could
	# "finish" hundreds of metres from the pin across undrivable terrain.
	var extended_starts:=_local_candidates(starts,100.0)
	var connected:=_shortest(extended_starts,local_goals)
	if not connected.is_empty():return connected
	return _shortest(extended_starts,_local_candidates(goals,60.0))

func _touches_road(candidate:Dictionary,road_id:int)->bool:
	var edge:Dictionary=network.edges[int(candidate.edge)]
	if int(edge.road)==road_id:return true
	if bool(edge.connector):
		for next in edge.next:
			if int(network.edges[int(next)].road)==road_id:return true
	return false

func _contact_candidates(candidates:Array[Dictionary],road_id:int)->Array[Dictionary]:
	var matched:Array[Dictionary]=[]
	if road_id<0:return matched
	for candidate in candidates:
		if _touches_road(candidate,road_id) and float(candidate.distance)<=PPM*(float(data.roads[road_id].get("width",12.0))*.5+6.0):
			matched.append(candidate)
	return _local_candidates(matched)

## Player-specific access policy: shortest actual directed route within
## admissible nearby snaps, with the contacted road preferred (exact ID,
## never a shared name). A fallback is explicitly reported as access to a
## different road, never an invented off-road route. Preserve the legacy
## plan() API and its race/police endpoint policies.
func waypoint_candidate_sets(from_m:Vector2,target_m:Vector2,heading:Vector2,
		start_layer:int,finish_layer:int,start_road_id:int=-1,finish_road_id:int=-1,moving:bool=false)->Array[Dictionary]:
	var starts:=_candidates(from_m*PPM,heading,"",start_layer,true)
	var goals:=_candidates(target_m*PPM,Vector2.ZERO,"",finish_layer,true)
	if starts.is_empty() or goals.is_empty():return []
	var local_starts:=_local_candidates(starts)
	var local_goals:=_local_candidates(goals)
	var contact_starts:Array[Dictionary]=[]
	var contact_goals:Array[Dictionary]=[]
	if start_road_id>=0 and start_road_id<data.roads.size():contact_starts=_contact_candidates(starts,start_road_id)
	if finish_road_id>=0 and finish_road_id<data.roads.size():contact_goals=_contact_candidates(goals,finish_road_id)
	var primary_starts:Array[Dictionary]=local_starts if contact_starts.is_empty() else contact_starts
	var primary_goals:Array[Dictionary]=local_goals if contact_goals.is_empty() else contact_goals
	# An actually moving vehicle shouldn't receive an immediate backwards
	# start on the opposite lane. Limit that safe direction only when a
	# nearby forward lane exists on its real contacted road.
	if moving and not contact_starts.is_empty():
		var forward:Array[Dictionary]=[]
		for item in contact_starts:
			if float(item.facing)>.35 and float(item.distance)<=float(contact_starts[0].distance)+PPM*4.0:forward.append(item)
		if not forward.is_empty():primary_starts=forward
	var tiers:Array[Dictionary]=[{"starts":primary_starts,"goals":primary_goals,"access_policy":"near"}]
	# A valid lane contact constrains the start road. If it is a terminal
	# or disconnected road, do not present a remote off-road shortcut as
	# the optimum. Nearby alternate access remains explicit and bounded.
	var wider_starts:=local_starts if not contact_starts.is_empty() else _local_candidates(starts,100.0)
	var wider_goals:=_local_candidates(goals,60.0)
	# When currently moving, keep the same directed road even in fallback
	# whenever a valid direction was found. No immediate illegal U-turn.
	if moving and not contact_starts.is_empty() and primary_starts!=contact_starts:wider_starts=primary_starts
	if wider_starts!=primary_starts:
		tiers.append({"starts":wider_starts,"goals":primary_goals,"access_policy":"alternate_access"})
	if wider_goals!=primary_goals:
		tiers.append({"starts":wider_starts,"goals":wider_goals,"access_policy":"alternate_access"})
	return tiers

func plan_waypoint(from_m:Vector2,target_m:Vector2,heading:=Vector2.ZERO,
		start_layer:int=0,finish_layer:int=0,start_road_id:int=-1,finish_road_id:int=-1,moving:bool=false)->Dictionary:
	if network==null or not from_m.is_finite() or not target_m.is_finite():return {}
	for tier in waypoint_candidate_sets(from_m,target_m,heading,start_layer,finish_layer,start_road_id,finish_road_id,moving):
		var result:=_shortest(tier.starts,tier.goals,true)
		if not result.is_empty():
			result["access_policy"]=tier.access_policy
			return result
	return {}

func _better_route(score:float,best:float,start:Dictionary,goal:Dictionary,best_start:Dictionary,best_goal:Dictionary)->bool:
	if score<best-.001:return true
	if not is_finite(best) or absf(score-best)>.001 or best_goal.is_empty():return false
	# Equal total metres: actually drive closer to the pin and start on
	# the nearer legal lane, rather than trading real road for off-road
	# access. Heading is the final deterministic tie-break, never cost.
	if absf(float(goal.distance)-float(best_goal.distance))>.001:return float(goal.distance)<float(best_goal.distance)
	if absf(float(start.distance)-float(best_start.distance))>.001:return float(start.distance)<float(best_start.distance)
	return float(start.get("facing",0))>float(best_start.get("facing",0))

func _better_root(cost:float,old_cost:float,start:Dictionary,old_root:Dictionary)->bool:
	if cost<old_cost-.001:return true
	if not is_finite(old_cost) or absf(cost-old_cost)>.001 or old_root.is_empty():return false
	if absf(float(start.distance)-float(old_root.distance))>.001:return float(start.distance)<float(old_root.distance)
	return float(start.get("facing",0))>float(old_root.get("facing",0))

func _shortest(starts: Array[Dictionary],goals: Array[Dictionary],allow_access_only:bool=false) -> Dictionary:
	var goal_edges: Dictionary={}
	for goal in goals:
		var key:=int(goal.edge)
		if not goal_edges.has(key):goal_edges[key]=[]
		goal_edges[key].append(goal)
	var distances: Dictionary={};var parents: Dictionary={};var roots: Dictionary={};var heap: Array=[]
	var best:=INF;var best_ids: Array[int]=[];var best_start: Dictionary={};var best_goal: Dictionary={}
	for start in starts:
		for goal in goal_edges.get(int(start.edge),[]):
			# No backwards travel on a directed lane, even when reversing
			# would be geometrically shorter. A legal loop can still reach it.
			if float(goal.progress)<float(start.progress):continue
			var score:=float(goal.progress)-float(start.progress)+float(start.score)+float(goal.score)
			if _better_route(score,best,start,goal,best_start,best_goal):
				best=score;best_ids=[int(start.edge)];best_start=start;best_goal=goal
		var cost:=float(network.edges[int(start.edge)].length_px)-float(start.progress)+float(start.score)
		if _better_root(cost,float(distances.get(int(start.edge),INF)),start,roots.get(int(start.edge),{})):
			distances[int(start.edge)]=cost;parents[int(start.edge)]=-1;roots[int(start.edge)]=start
			_push(heap,[cost,int(start.edge)])
	# Multi-source Dijkstra minimizes measured lane and junction-connector
	# length. Nonnegative costs and a min-heap guarantee the shortest legal
	# path; every successor comes from the runtime directed traffic graph.
	while not heap.is_empty():
		var entry:=_pop(heap);var cost:=float(entry[0]);var id:=int(entry[1])
		if cost>float(distances.get(id,INF))+.001:continue
		if cost>best+.001:break
		for raw_next in network.edges[id].next:
			var next:=int(raw_next)
			for goal in goal_edges.get(next,[]):
				var score:=cost+float(goal.progress)+float(goal.score)
				if not _better_route(score,best,roots[id],goal,best_start,best_goal):continue
				var sequence: Array[int]=[next];var cursor:=id
				while cursor>=0:
					sequence.push_front(cursor)
					cursor=int(parents[cursor])
				best=score;best_ids=sequence;best_start=roots[id];best_goal=goal
			var proposed:=cost+float(network.edges[next].length_px)
			if _better_root(proposed,float(distances.get(next,INF)),roots[id],roots.get(next,{})):
				distances[next]=proposed;parents[next]=id;roots[next]=roots[id]
				_push(heap,[proposed,next])
	if best_ids.is_empty():return {}
	var points:=PackedVector2Array();var length:=0.0
	var spans: Array[Dictionary]=[]
	for i in best_ids.size():
		var edge: Dictionary=network.edges[best_ids[i]]
		var begin:=float(best_start.progress) if i==0 else 0.0
		var end:=float(best_goal.progress) if i==best_ids.size()-1 else float(edge.length_px)
		spans.append({"edge":best_ids[i],"begin":begin,"end":end})
		for p in Lanes.slice_path(edge.points,edge.stations,begin,end):
			if not points.is_empty() and points[-1].distance_to(p/PPM)<.01:continue
			if not points.is_empty():length+=points[-1].distance_to(p/PPM)
			points.append(p/PPM)
	if points.is_empty() or (points.size()<2 and not allow_access_only):return {}
	return {"points_m":points,"edges":best_ids,"length_m":length,"spans":spans,
		"start_access_distance_m":float(best_start.distance)/PPM,
		"road_destination_m":Vector2(best_goal.nearest)/PPM,
		"access_distance_m":float(best_goal.distance)/PPM,"distance_cost_m":best/PPM}
