extends Node2D
## Shared top-down running, brake and reverse lights for player, rival,
## multiplayer and traffic cars. Sprite-space glow avoids a Light2D per car.
## Lamps use the visible body silhouette and optional per-model UV anchors.
const DEFAULT_BOUNDS := Rect2(Vector2(-19.0,-38.0),Vector2(38.0,76.0))
var vehicle: Node2D
var rear_points: Array[Vector2] = []
var front_points: Array[Vector2] = []
var braking := false
var reversing := false
var _ready_to_draw := false

static func rear_points_from_bounds(bounds: Rect2, left_uv: Vector2 = Vector2(.20,.925),
		right_uv: Vector2 = Vector2(.80,.925)) -> Array[Vector2]:
	return [bounds.position+bounds.size*left_uv,
		bounds.position+bounds.size*right_uv]

static func brake_lights_active(brake_input: float, handbrake_input: float,
		in_reverse: bool) -> bool:
	return not in_reverse and maxf(brake_input,handbrake_input*.65) > .12

static func points_for(body: Node2D, front: bool = false) -> Array[Vector2]:
	var bounds: Rect2 = DEFAULT_BOUNDS
	var left_uv := Vector2(.20,.925)
	var right_uv := Vector2(.80,.925)
	var rig: Node = body.get_node_or_null("Art/Wheels")
	if is_instance_valid(rig):
		var fitted: Rect2 = rig.get("visible_bounds")
		if fitted.has_area():
			bounds=fitted
		var appearance: Resource = rig.get("appearance") as Resource
		if appearance != null:
			left_uv=appearance.get("rear_light_left_uv")
			right_uv=appearance.get("rear_light_right_uv")
	elif body.is_in_group("traffic_vehicle"):
		var raw_width: Variant=body.get("width_px")
		var raw_length: Variant=body.get("length_px")
		# Incomplete traffic proxies may not expose dimensions.
		if (raw_width is float or raw_width is int) and (raw_length is float or raw_length is int):
			var width: float=float(raw_width)
			var length: float=float(raw_length)
			if is_finite(width) and is_finite(length) and width>0 and length>0:
				bounds=Rect2(Vector2(-width*.5,-length*.5),Vector2(width,length))
	if front:
		return [bounds.position+bounds.size*Vector2(.20,.075), bounds.position+bounds.size*Vector2(.80,.075)]
	return rear_points_from_bounds(bounds,left_uv,right_uv)

func _ready() -> void:
	if not is_instance_valid(vehicle):
		vehicle=get_parent() as Node2D
	# Above the vehicle roof, below the overhead ground tree crown.
	z_index=1
	material=Finish.emission()
	_refresh()

const Finish=preload("res://scripts/visual/motor_finish.gd")
var _power:=-1.0
var _distance_clock:=0.0
var _culled:=false

func _process(dt: float) -> void:
	_distance_clock-=dt
	if _distance_clock<=0.0:
		_distance_clock=.18
		_culled=not get_viewport_rect().grow(520).has_point(get_global_transform_with_canvas().origin)
		visible=not _culled
	if not _culled:_refresh()

func _refresh() -> void:
	if not is_instance_valid(vehicle):
		return
	# Lamp anchors and glow radii are authored in the body's rest coordinates.
	# Copy its complete local transform, not just the scale, to keep them fitted.
	var art:=vehicle.get_node_or_null("Art") as Node2D
	if is_instance_valid(art):transform=art.transform
	var next_brake := false
	var next_reverse := false
	if vehicle is VehicleController2D:
		var car := vehicle as VehicleController2D
		next_brake=brake_lights_active(car.brake,car.handbrake,car.reversing)
		next_reverse=car.reversing
	else:
		next_brake=bool(vehicle.get("brake_lights_on"))
		next_reverse=bool(vehicle.get("reverse_lights_on"))
	var covered:=vehicle is VehicleController2D and (vehicle as VehicleController2D).road_layer<0
	var power:=snappedf((1.0 if covered else maxf(Finish.night,Finish.moisture*.42))*Finish.lamp_power,.05)
	if _ready_to_draw and not is_instance_valid(art) and braking==next_brake and reversing==next_reverse and power==_power:return
	var next_points:=points_for(vehicle)
	var next_front:=points_for(vehicle,true)
	if _ready_to_draw and power==_power and next_brake==braking and next_reverse==reversing and next_points==rear_points and next_front==front_points:
		return
	_power=power
	braking=next_brake
	reversing=next_reverse
	rear_points=next_points
	front_points=next_front
	_ready_to_draw=true
	queue_redraw()

func _bloom(at:Vector2,span:Vector2,tint:Color) -> void:
	draw_texture_rect(Finish.texture(),Rect2(at-span*.5,span),false,tint)

func _draw() -> void:
	if not _ready_to_draw:return
	var cold:=Color(.90,.94,1.0)
	for point in front_points:
		if _power>.02:
			var side:=signf(point.x)
			# Overlapping feathered pools avoid hard cone edges and extra viewports.
			_bloom(point+Vector2(side*22,-132),Vector2(160,334),Color(cold,.20*_power))
			_bloom(point+Vector2(side*5,-45),Vector2(64,144),Color(cold,.26*_power))
			_bloom(point,Vector2(31,22),Color(cold,.55*_power))
		draw_line(point-Vector2(3,0),point+Vector2(3,0),Color(cold,.14+.75*_power),2.1,true)
	for point in rear_points:
		var tint:=cold if reversing else Color(1,.077,.026)
		var bright:=1.0 if braking or reversing else .22+.22*_power
		draw_line(point-Vector2(3.6,0),point+Vector2(3.6,0),Color(tint,bright),2.4,true)
		_bloom(point,Vector2(29,20),Color(tint,bright*.77))
		if braking or reversing:
			_bloom(point+Vector2(0,21),Vector2(57,94),Color(tint,.13+.19*_power))
