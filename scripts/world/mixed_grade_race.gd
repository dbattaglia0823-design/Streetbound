extends RefCounted
## A narrow opt-in for sanctioned mixed-grade dedicated circuit racing.
## Trusted local authored points and compiled directed lane spans are the
## only inputs: never use client-supplied grade, gates or route progress.
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const Geometry=preload("res://scripts/world/map_geometry.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const GateShape=preload("res://scripts/world/race_gate_shape.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const PPM:=20.0
const FLAT_TOLERANCE:=.06
const MAX_LEG_M:=240.0
const MIN_GATES:=8

static func is_mixed(definition:Dictionary)->bool:
	var points:Array=definition.get("points",[])
	if points.is_empty() or not points[0] is Dictionary:return false
	var first:=Objective.point_layer(points[0])
	return points.any(func(point):return point is Dictionary and Objective.point_layer(point)!=first)

static func _track_road(road:Dictionary)->bool:
	return str(road.get("kind",""))=="track" and str(road.get("surface","")) in ["ASPHALT","TRACK","CONCRETE"] and float(road.get("width",0.0))<=40.0 and not road.has("jump")

static func _flat_track(road:Dictionary,layer:int)->bool:
	if not _track_road(road) or Elevation.endpoint_layer(road,true)!=layer or Elevation.endpoint_layer(road,false)!=layer:return false
	for at in road.get("elevation",{}).get("point_layers",[]):
		if int(at)!=layer:return false
	return true

## Physical flat road membership for a particular gate. Ground contact
## cannot use elevation_at alone (ordinary ground roads have no grade ID).
static func flat_contact(world:Node2D,at:Vector2,layer:int,expected_road:int=-1)->Dictionary:
	if not is_instance_valid(world) or not at.is_finite() or layer<0 or layer>Elevation.MAX_LAYER:return {}
	var nearest:=Geometry.nearest_road(world,at*PPM,22.0,func(road:Dictionary,_p:Vector2)->bool:
		return _flat_track(road,layer) and (expected_road<0 or int(road.get("id",-2))==expected_road))
	if nearest.is_empty() or float(nearest.distance_to_road_edge_m)>-.85:return {}
	var road_id:=int(nearest.road_id)
	if layer==0:
		var surface:Dictionary=world.surface_at(at*PPM)
		if str(surface.get("name",""))!="ASPHALT" or float(surface.get("grip",0))<.99:return {}
	else:
		var grade:Dictionary=world.elevation_at(at*PPM,road_id,float(layer)*Elevation.HEIGHT_M)
		if grade.is_empty() or int(grade.get("road",-1))!=road_id or absf(float(grade.get("height_m",INF))-float(layer)*Elevation.HEIGHT_M)>FLAT_TOLERANCE or Vector2(grade.get("gradient",Vector2.INF)).length()>.001:return {}
	return {"road":road_id,"layer":layer,"width":float(nearest.road_width_m)}

static func flat_vehicle_contact(world:Node2D,car:VehicleController2D)->Dictionary:
	if not is_instance_valid(car) or car.surface_provider!=world or car.garage_ghost or car.is_airborne():return {}
	var layer:=int(car.road_layer)
	if not Objective.matches(car,layer) or absf(car.elevation_m-float(layer)*Elevation.HEIGHT_M)>FLAT_TOLERANCE:return {}
	var road:=car.road_contact_id()
	if layer>0 and road<0:return {}
	return flat_contact(world,car.global_position/PPM,layer,road if layer>0 else -1)

## During a leg the real grade may be sloped. Ordinary ground tracks use
## the same physical flat-contact test. Only authorised route road IDs
## count; a different deck or grass shortcut does not count as pavement.
static func vehicle_road(world:Node2D,car:VehicleController2D,flat:Dictionary={})->int:
	if not is_instance_valid(car) or car.surface_provider!=world or car.is_airborne():return -1
	var id:=car.road_contact_id()
	if id>=0 and id<world.data.roads.size() and _track_road(world.data.roads[id]):
		var grade:Dictionary=world.elevation_at(car.global_position,id,car.elevation_m)
		if not grade.is_empty() and int(grade.get("road",-1))==id and absf(float(grade.get("height_m",INF))-car.elevation_m)<.65:return id
	return int(flat.get("road",-1)) if not flat.is_empty() else int(flat_vehicle_contact(world,car).get("road",-1))

static func grid_contact(world:Node2D,pose:Dictionary)->Dictionary:
	if pose.is_empty():return {}
	var at:=Grid.point(pose)
	var center:=flat_contact(world,at,0)
	if center.is_empty():return {}
	var heading:=Vector2.UP.rotated(Grid.angle(pose))
	for ahead in [-Grid.CAR_SIZE_M.y*.5,Grid.CAR_SIZE_M.y*.5]:
		for side in [-Grid.CAR_SIZE_M.x*.5,Grid.CAR_SIZE_M.x*.5]:
			if flat_contact(world,at+heading*float(ahead)+heading.orthogonal()*float(side),0,int(center.road)).is_empty():return {}
	return center

## The directed spline may contain centimetre-scale lane join samples at
## the inner radius of a tight chicane. Use the same 6m navigation-scale
## direction chord, not a one-pixel derivative, for the physical gate.
static func _leg_tangent(path:PackedVector2Array,arrival:bool)->Vector2:
	var at:=path[-1] if arrival else path[0]
	var remaining:=6.0
	for j in range(1,path.size()):
		var a:=path[path.size()-j] if arrival else path[j-1]
		var b:=path[path.size()-j-1] if arrival else path[j]
		var length:=a.distance_to(b)
		if length<=.001:continue
		if remaining<=length:
			var other:=a.lerp(b,remaining/length)
			return (at-other).normalized() if arrival else (other-at).normalized()
		remaining-=length
	return (path[-1]-path[0]).normalized()

static func _leg(world:Node2D,graph:RefCounted,planner:RefCounted,a:Vector2,b:Vector2,source:Dictionary,target:Dictionary)->Dictionary:
	var start_id:=int(source.road)
	var end_id:=int(target.road)
	var start_layer:=int(source.layer)
	var end_layer:=int(target.layer)
	if absi(end_layer-start_layer)>1:return {}
	var planned:Dictionary=planner.plan(a,b,(b-a).normalized(),str(world.data.roads[start_id].name),str(world.data.roads[end_id].name),start_layer,end_layer)
	if planned.is_empty():return {}
	var path:PackedVector2Array=planned.get("points_m",PackedVector2Array())
	var spans:Array=planned.get("spans",[])
	var length:=float(planned.get("length_m",INF))
	if path.size()<2 or spans.is_empty() or not is_finite(length) or length<5.0 or length>MAX_LEG_M or length>maxf(40.0,a.distance_to(b)*2.8+20.0):return {}
	if path[0].distance_to(a)>minf(10.0,float(source.width)*.5) or path[-1].distance_to(b)>minf(10.0,float(target.width)*.5):return {}
	var previous_edge:=-1
	var previous_height:=float(start_layer)*Elevation.HEIGHT_M
	var allowed:Dictionary={start_id:true,end_id:true}
	var changed:=false
	for span in spans:
		var edge_id:=int(span.edge)
		if edge_id<0 or edge_id>=graph.edges.size():return {}
		var edge:Dictionary=graph.edges[edge_id]
		var road_id:=int(edge.road)
		if road_id<0 or road_id>=world.data.roads.size() or not _track_road(world.data.roads[road_id]) or bool(edge.get("stunt_jump",false)) or str(edge.get("turn",""))=="u_turn":return {}
		if previous_edge>=0 and edge_id not in graph.edges[previous_edge].next:return {}
		if previous_edge<0 and road_id!=start_id:return {}
		var begin_height:=Elevation.edge_height_at(edge,float(span.begin))
		var end_height:=Elevation.edge_height_at(edge,float(span.end))
		if absf(previous_height-begin_height)>FLAT_TOLERANCE:return {}
		var low:=float(mini(start_layer,end_layer))*Elevation.HEIGHT_M-FLAT_TOLERANCE
		var high:=float(maxi(start_layer,end_layer))*Elevation.HEIGHT_M+FLAT_TOLERANCE
		if minf(begin_height,end_height)<low or maxf(begin_height,end_height)>high:return {}
		if signf(end_height-begin_height)!=0.0 and absf(end_height-begin_height)>FLAT_TOLERANCE:
			if start_layer==end_layer or signf(end_height-begin_height)!=signf(float(end_layer-start_layer)) or not bool(edge.get("grade_road",false)):return {}
			changed=true
		allowed[road_id]=true
		previous_height=end_height
		previous_edge=edge_id
	if previous_edge<0 or int(graph.edges[previous_edge].road)!=end_id or absf(previous_height-float(end_layer)*Elevation.HEIGHT_M)>FLAT_TOLERANCE or changed!=(start_layer!=end_layer):return {}
	var incoming:=_leg_tangent(path,true)
	var outgoing:=_leg_tangent(path,false)
	if incoming.length_squared()<.9 or outgoing.length_squared()<.9:return {}
	return {"path":path,"incoming":incoming,"outgoing":outgoing,"roads":allowed,"length":length}

## A custom thin gate may sit between the directed lane centers. Keep
## the verified original lane and grade spans, replacing only a short flat
## end on the same physical track road with a gentle center approach.
static func _aim_flat_end(world:Node2D,path:PackedVector2Array,point:Dictionary,contact:Dictionary,arrival:bool)->PackedVector2Array:
	if not point.has("shape") or path.size()<2:return path
	var ordered:=path.duplicate()
	if arrival:ordered.reverse()
	var center:=Grid.point(point)
	var original:=ordered[0]
	if center.distance_to(original)<.10:return path
	var wanted:=clampf(center.distance_to(original)*3.0,5.0,24.0)
	var traveled:=0.0
	var result:=PackedVector2Array()
	for i in range(1,ordered.size()-1):
		if flat_contact(world,ordered[i],int(contact.layer),int(contact.road)).is_empty():break
		traveled+=ordered[i-1].distance_to(ordered[i])
		if traveled<wanted:continue
		var destination:=ordered[i]
		var clear:=true
		var samples:=maxi(1,ceili(center.distance_to(destination)))
		for j in range(samples+1):
			if flat_contact(world,center.lerp(destination,float(j)/samples),int(contact.layer),int(contact.road)).is_empty():clear=false;break
		if not clear:continue
		result.append(center)
		for j in range(i,ordered.size()):result.append(ordered[j])
		if arrival:result.reverse()
		return result
	# A wide shape that already contains the legal lane needs no new path.
	return path if GateShape.contains(point,original,0.0) else PackedVector2Array()

static func build(definition:Dictionary,world:Node2D,graph:RefCounted=null)->Dictionary:
	if not is_instance_valid(world) or not is_mixed(definition) or str(definition.get("mode",""))!="circuit" or str(definition.get("race_kind","circuit"))!="circuit" or str(definition.get("competition","standard"))!="standard" or definition.get("race_heat",0)!=0:return {}
	var points:Array=definition.get("points",[])
	if points.size()<MIN_GATES or points.size()>100 or Objective.point_layer(points[0])!=0:return {}
	var anchors:PackedVector2Array=PackedVector2Array()
	var contacts:Array[Dictionary]=[]
	for point in points:
		if not point is Dictionary or not Objective.valid_layer(point.get("road_layer",0)) or Objective.point_layer(point)<0:return {}
		var p:=Grid.point(point)
		var contact:=flat_contact(world,p,Objective.point_layer(point))
		if contact.is_empty():return {}
		if not anchors.is_empty() and p.distance_to(anchors[-1])<5.0:return {}
		anchors.append(p)
		contacts.append(contact)
	# The finish/start and actual grid share one physical flat ground track.
	var poses:Array[Dictionary]=[]
	for i in 4:
		var pose:Dictionary=Grid.player_slot(definition) if i==0 else (definition.get("enemy_starts",[])[i-1] if i-1<definition.get("enemy_starts",[]).size() else Grid.default_enemy(Grid.player_slot(definition),i-1,str(definition.get("formation","single_file"))))
		if not Grid.valid_pose(pose,float(world.data.size[0]),float(world.data.size[1])):return {}
		var grade:=grid_contact(world,pose)
		if grade.is_empty() or int(grade.road)!=int(contacts[0].road):return {}
		for other in poses:
			if not Grid.separated(other,pose):return {}
		poses.append(pose)
	if graph==null:
		graph=Network.new()
		graph.build(world.data,true,false,true)
	var planner:=Planner.new()
	planner.setup(graph,world.data)
	var route:=PackedVector2Array()
	var legs:Array[Dictionary]=[]
	var traveled:=0.0
	for i in anchors.size():
		var j:=(i+1)%anchors.size()
		var leg:=_leg(world,graph,planner,anchors[i],anchors[j],contacts[i],contacts[j])
		if leg.is_empty():return {}
		var path:PackedVector2Array=leg.path
		if points[i].has("shape") or points[j].has("shape"):
			path=_aim_flat_end(world,path,points[i],contacts[i],false)
			if path.is_empty():return {}
			path=_aim_flat_end(world,path,points[j],contacts[j],true)
			if path.is_empty():return {}
			leg.path=path
			leg.incoming=_leg_tangent(path,true);leg.outgoing=_leg_tangent(path,false)
			leg.length=0.0
			for k in range(1,path.size()):leg.length+=path[k-1].distance_to(path[k])
			if float(leg.length)>MAX_LEG_M:return {}
		if not route.is_empty() and route[-1].distance_to(path[0])>minf(10.0,float(contacts[i].width)*.5):return {}
		for p in path:
			if route.is_empty() or route[-1].distance_to(p)>.1:route.append(p)
		traveled+=float(leg.length)
		leg["station"]=traveled
		legs.append(leg)
	if route.size()<2 or traveled<120.0 or route[-1].distance_to(route[0])>minf(10.0,float(contacts[0].width)*.5):return {}
	var nav:=Navigation.new()
	nav.setup(route,true)
	var gates:Array[Dictionary]=[]
	for i in anchors.size():
		var j:=(i+1)%anchors.size()
		var arrival:Vector2=legs[i].incoming
		var departure:Vector2=legs[j].outgoing
		if arrival.dot(departure)<.35:return {}
		gates.append({"position":anchors[j],"forward":(arrival+departure).normalized(),"road_layer":int(contacts[j].layer),"road_id":int(contacts[j].road),"radius":minf(float(definition.get("checkpoint_radius",16)),float(contacts[j].width)*.5-.85),"leg_roads":legs[i].roads,"station":float(legs[i].station)})
	return {"navigation":nav,"gates":gates,"length":float(nav.length_m)}
