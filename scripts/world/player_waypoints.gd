extends Node
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
signal changed
const Network=preload("res://scripts/world/traffic_network.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
var world: Node2D
var player: VehicleController2D
var planner:=Planner.new()
var active:=false
var destination_m:=Vector2.ZERO
var destination_name:="Waypoint"
var destination_layer:=0
var navigation: RefCounted
var remaining_m:=0.0
var destination_access_m:=0.0
var status:=""
var suspended:=false
var route_revision:=0
var _clock:=0.0
var _retry_clock:=0.0
var _last_station:=0.0

func _ready() -> void:
	name="PlayerWaypoints"
	var graph:=Network.new();graph.build(world.data,true)
	planner.setup(graph,world.data)

func set_destination(point_m: Vector2,title: String="Waypoint", layer: int=0) -> bool:
	if not ObjectiveLayer.valid_layer(layer):return false
	var extent:=Vector2(world.data.size[0],world.data.size[1])
	if not point_m.is_finite() or not Rect2(Vector2.ZERO,extent).has_point(point_m):return false
	destination_m=point_m;destination_name=title;destination_layer=layer;active=true;_clock=0
	_reroute()
	return true

func clear_destination() -> void:
	active=false;navigation=null;remaining_m=0;destination_access_m=0;status="";route_revision+=1;suspended=false;_last_station=0
	changed.emit()

func _contact_road(at_px:Vector2,layer:int,known:int=-1)->int:
	if known>=0 and known<world.data.roads.size():return known
	if layer!=0 or not world.has_method("nearest_road_at"):return -1
	var nearest:Dictionary=world.nearest_road_at(at_px,16.0)
	if nearest.is_empty() or float(nearest.get("distance_to_road_edge_m",INF))>0.0:return -1
	var id:=int(nearest.get("road_id",-1))
	if id<0 or id>=world.data.roads.size() or world.data.roads[id].has("elevation"):return -1
	return id

func _reroute() -> void:
	var start_road:=_contact_road(player.global_position,player.road_layer,player.road_contact_id())
	var goal_road:=_contact_road(destination_m*20,destination_layer)
	var moving:=player.linear_velocity.length()>2.0
	var heading:=player.linear_velocity.normalized() if moving else Vector2.UP.rotated(player.rotation)
	var result:=planner.plan_waypoint(player.global_position/20,destination_m,heading,player.road_layer,destination_layer,start_road,goal_road,moving)
	navigation=null;_last_station=0;destination_access_m=0;route_revision+=1;_retry_clock=2.0
	if result.is_empty():
		remaining_m=player.global_position.distance_to(destination_m*20)/20
		status="No connected road route — move closer to a road"
		if player.road_layer==0 and destination_layer==0 and remaining_m>0:
			status="No connected road route · direct distance to destination"
	else:
		navigation=Navigation.new();navigation.setup(result.points_m,false)
		if navigation.points_m.is_empty():
			# Valid zero-length road route: the pin may be just beyond the
			# road at this nearest legal access point. Keep the anchor and
			# explicit final access distance; never draw a fake road leg.
			navigation.points_m=PackedVector2Array([result.points_m[0]])
			navigation.stations_m=PackedFloat64Array([0.0])
		destination_access_m=float(result.access_distance_m)
		remaining_m=float(navigation.length_m)+destination_access_m+float(result.start_access_distance_m)
		var start_access:=float(result.start_access_distance_m)
		if destination_access_m>=20.0:
			status="Reach highlighted road; finish off-road" if start_access>=20.0 else "Follow roads; finish off-road"
		elif start_access>=20.0 or str(result.get("access_policy",""))=="alternate_access":
			status="Reach highlighted road, then follow route"
		else:status="Follow shortest road route"
	changed.emit()

func _process(dt: float) -> void:
	if not active or not is_instance_valid(player):return
	_clock-=dt;_retry_clock-=dt
	if _clock>0:return
	_clock=.35
	suspended=false
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if str(race.get("state")) in ["countdown","running"]:suspended=true;break
	if suspended:return
	var position_m:=player.global_position/20
	if ObjectiveLayer.matches(player,destination_layer) and position_m.distance_to(destination_m)<=16:
		active=false;navigation=null;remaining_m=0;destination_access_m=0;status="Arrived · "+destination_name;route_revision+=1
		changed.emit();return
	if navigation==null:
		remaining_m=position_m.distance_to(destination_m)
		if _retry_clock<=0:_reroute()
		else:changed.emit()
		return
	var station:=float(navigation.station_at(position_m))
	# Include the approach to the road until the car actually joins the route.
	var entry_m:=position_m.distance_to(navigation.points_m[0]) if station<=1.0 else 0.0
	remaining_m=maxf(0,float(navigation.length_m)-station)+destination_access_m+entry_m
	var deviation:=position_m.distance_to(navigation.point_at(station))
	if _retry_clock<=0 and (deviation>22 or station<_last_station-25):
		_reroute();return
	_last_station=maxf(_last_station,station)
	changed.emit()
