extends Node2D
## Shared artwork-aligned running/brake/reverse lighting. The painted source
## lamps remain visible; emitters use source pixel UV metadata, never a generic
## opaque horizontal bar over the car. No texture sampling during gameplay.
const DEFAULT_BOUNDS := Rect2(Vector2(-19.0,-38.0),Vector2(38.0,76.0))
const DEFAULT_REAR_LEFT:=Vector2(.20,.925)
const DEFAULT_REAR_RIGHT:=Vector2(.80,.925)
const LAYOUT_PATH:="res://data/vehicle_lamp_layouts.json"
const Finish=preload("res://scripts/visual/motor_finish.gd")
static var _source_layouts:Dictionary={}
static var _layouts_loaded:=false

var vehicle: Node2D
var rear_points: Array[Vector2] = []
var front_points: Array[Vector2] = []
var reverse_points: Array[Vector2] = []
var _front_lenses:Array[Dictionary]=[]
var _rear_lenses:Array[Dictionary]=[]
var _reverse_lenses:Array[Dictionary]=[]
var braking := false
var reversing := false
var _ready_to_draw := false
var _layout_ready:=false
var _cached_sprite:Sprite2D
var _cached_texture:Texture2D
var _cached_transform:=Transform2D.IDENTITY
var _cached_region:=Rect2()
var _cached_appearance:Resource
var _cached_bounds:=Rect2()
var layout_rebuilds:=0
var _power:=-1.0
var _distance_clock:=0.0
var _culled:=false

static func rear_points_from_bounds(bounds: Rect2, left_uv: Vector2 = DEFAULT_REAR_LEFT,
		right_uv: Vector2 = DEFAULT_REAR_RIGHT) -> Array[Vector2]:
	return [bounds.position+bounds.size*left_uv,
		bounds.position+bounds.size*right_uv]

static func brake_lights_active(brake_input: float, handbrake_input: float,
		in_reverse: bool) -> bool:
	return not in_reverse and maxf(brake_input,handbrake_input*.65) > .12

static func sprite_for(body:Node2D)->Sprite2D:
	var sprite:=body.get_node_or_null("Art/Sprite") as Sprite2D
	return sprite if is_instance_valid(sprite) else body.get_node_or_null("VehicleArtwork") as Sprite2D

static func _bounds_for(body:Node2D)->Rect2:
	var rig:=body.get_node_or_null("Art/Wheels")
	if is_instance_valid(rig):
		var fitted:Rect2=rig.get("visible_bounds")
		if fitted.has_area():return fitted
	if body.is_in_group("traffic_vehicle"):
		var width:Variant=body.get("width_px");var length:Variant=body.get("length_px")
		if (width is float or width is int) and (length is float or length is int):
			var span:=Vector2(float(width),float(length))
			if span.is_finite() and span.x>0 and span.y>0:return Rect2(-span*.5,span)
	return DEFAULT_BOUNDS

static func _appearance_for(body:Node2D)->Resource:
	var rig:=body.get_node_or_null("Art/Wheels")
	return rig.get("appearance") as Resource if is_instance_valid(rig) else null

static func _source_row(texture:Texture2D)->Dictionary:
	if not _layouts_loaded:
		_layouts_loaded=true
		var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_PATH))
		if parsed is Dictionary and int(parsed.get("version",0))==1 and parsed.get("sources",{}) is Dictionary:
			_source_layouts=parsed.sources
	if texture==null:return {}
	var row:Variant=_source_layouts.get(texture.resource_path,{})
	if not row is Dictionary:return {}
	var source_size:Variant=row.get("size",[])
	if not source_size is Array or source_size.size()!=2 or Vector2(float(source_size[0]),float(source_size[1]))!=texture.get_size():return {}
	return row

static func source_point(sprite:Sprite2D,uv:Vector2)->Vector2:
	# Sprite-space coordinates map through the actual crop, flip, scale,
	# orientation and offset. Works for side-facing old artwork, fitted
	# player body transforms, commercial traffic replacement regions and police.
	if not is_instance_valid(sprite) or sprite.texture==null or not uv.is_finite():return Vector2.INF
	var dim:=sprite.texture.get_size()
	var region:=sprite.region_rect if sprite.region_enabled else Rect2(Vector2.ZERO,dim)
	var local:=uv*dim-region.position
	if not Rect2(Vector2.ZERO,region.size).grow(.5).has_point(local):return Vector2.INF
	if sprite.flip_h:local.x=region.size.x-local.x
	if sprite.flip_v:local.y=region.size.y-local.y
	if sprite.centered:local-=region.size*.5
	return sprite.transform*(local+sprite.offset)

static func _mapped_lenses(sprite:Sprite2D,raw:Variant,bounds:Rect2,front:bool)->Array[Dictionary]:
	var out:Array[Dictionary]=[]
	if not raw is Array or raw.size()!=2:return out
	for data in raw:
		if not data is Array or data.size()!=5 or typeof(data[4])!=TYPE_BOOL:return []
		for i in 4:
			if typeof(data[i]) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(data[i])) or float(data[i])<0 or float(data[i])>1:return []
		var point:=source_point(sprite,Vector2(float(data[0]),float(data[1])))
		if not point.is_finite() or not bounds.grow(3.0).has_point(point):return []
		if (front and point.y>=bounds.get_center().y) or (not front and point.y<=bounds.get_center().y):return []
		var span:=Vector2(clampf(bounds.size.x*float(data[2]),1.2,15.0),clampf(bounds.size.y*float(data[3]),1.0,12.0))
		out.append({"point":point,"span":span,"evidence":bool(data[4])})
	if out[0].point.x>=out[1].point.x:return []
	return out

static func _fallback_lenses(points:Array[Vector2])->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	for point in points:result.append({"point":point,"span":Vector2(3.0,1.5),"evidence":false})
	return result

static func fitted_layout(body:Node2D)->Dictionary:
	var bounds:=_bounds_for(body)
	var appearance:=_appearance_for(body)
	var sprite:=sprite_for(body)
	var source:=_source_row(sprite.texture if is_instance_valid(sprite) else null)
	var front:=_mapped_lenses(sprite,source.get("front",[]),bounds,true)
	var rear:=_mapped_lenses(sprite,source.get("rear",[]),bounds,false)
	var reverse:=_mapped_lenses(sprite,source.get("reverse",[]),bounds,false)
	var front_calibrated:=not front.is_empty()
	var rear_calibrated:=not rear.is_empty()
	if front.is_empty():front=_fallback_lenses([bounds.position+bounds.size*Vector2(.20,.09),bounds.position+bounds.size*Vector2(.80,.09)])
	var left:=DEFAULT_REAR_LEFT;var right:=DEFAULT_REAR_RIGHT
	if appearance!=null:
		left=appearance.get("rear_light_left_uv")
		right=appearance.get("rear_light_right_uv")
	# Existing explicit artist overrides still win; calibrated production
	# catalog models retain their default legacy fields and use source metadata.
	if rear.is_empty() or left!=DEFAULT_REAR_LEFT or right!=DEFAULT_REAR_RIGHT:
		rear=_fallback_lenses(rear_points_from_bounds(bounds,left,right));reverse=[];rear_calibrated=false
	return {"front":front,"rear":rear,"reverse":reverse,"source_calibrated":not source.is_empty(),"front_calibrated":front_calibrated,"rear_calibrated":rear_calibrated}

static func _points(lenses:Array[Dictionary])->Array[Vector2]:
	var result:Array[Vector2]=[]
	for lens in lenses:result.append(lens.point)
	return result

static func points_for(body:Node2D,front:bool=false)->Array[Vector2]:
	# Wet reflections consume the same cached live emitters. Their draw pass
	# never resamples sprite art or reconstructs per-frame metadata arrays.
	var lights:=body.get_node_or_null("RearLights")
	if is_instance_valid(lights) and bool(lights.get("_layout_ready")):
		return lights.front_points if front else lights.rear_points
	var fitted:=fitted_layout(body)
	return _points(fitted.front if front else fitted.rear)

static func reverse_points_for(body:Node2D)->Array[Vector2]:
	var lights:=body.get_node_or_null("RearLights")
	if is_instance_valid(lights) and bool(lights.get("_layout_ready")):
		return lights.reverse_points if not lights.reverse_points.is_empty() else lights.rear_points
	var fitted:=fitted_layout(body)
	return _points(fitted.reverse if not fitted.reverse.is_empty() else fitted.rear)

func _ready() -> void:
	if not is_instance_valid(vehicle):vehicle=get_parent() as Node2D
	# Above the vehicle roof, below the overhead ground tree crown.
	z_index=1
	material=Finish.emission()
	_refresh()

func _process(dt:float)->void:
	_distance_clock-=dt
	if _distance_clock<=0.0:
		_distance_clock=.18
		_culled=not get_viewport_rect().grow(520).has_point(get_global_transform_with_canvas().origin)
		visible=not _culled
	if not _culled:_refresh()

func _refresh_layout()->bool:
	var sprite:=sprite_for(vehicle)
	var texture:=sprite.texture if is_instance_valid(sprite) else null
	var sprite_transform:=sprite.transform if is_instance_valid(sprite) else Transform2D.IDENTITY
	var sprite_region:=sprite.region_rect if is_instance_valid(sprite) and sprite.region_enabled else Rect2()
	var appearance:=_appearance_for(vehicle)
	var bounds:=_bounds_for(vehicle)
	if _layout_ready and sprite==_cached_sprite and texture==_cached_texture and sprite_transform==_cached_transform and sprite_region==_cached_region and appearance==_cached_appearance and bounds==_cached_bounds:return false
	_cached_sprite=sprite;_cached_texture=texture;_cached_transform=sprite_transform;_cached_region=sprite_region;_cached_appearance=appearance;_cached_bounds=bounds
	var fitted:=fitted_layout(vehicle)
	_front_lenses=fitted.front;_rear_lenses=fitted.rear;_reverse_lenses=fitted.reverse
	front_points=_points(_front_lenses);rear_points=_points(_rear_lenses);reverse_points=_points(_reverse_lenses)
	_layout_ready=true
	layout_rebuilds+=1
	return true

func _refresh()->void:
	if not is_instance_valid(vehicle):return
	# The source points describe the body's rest coordinates. Copy the shared
	# tilt/lift animation every tick; no independent per-lamp suspension.
	var art:=vehicle.get_node_or_null("Art") as Node2D
	if is_instance_valid(art):transform=art.transform
	# Traffic artwork is selected once before this node enters the tree.
	# Avoid performing even a geometry cache lookup on every ambient tick.
	var layout_changed:=_refresh_layout() if vehicle is VehicleController2D or not _layout_ready else false
	var next_brake:=false;var next_reverse:=false
	if vehicle is VehicleController2D:
		var car:=vehicle as VehicleController2D
		next_brake=brake_lights_active(car.brake,car.handbrake,car.reversing)
		next_reverse=car.reversing
	else:
		next_brake=bool(vehicle.get("brake_lights_on"))
		next_reverse=bool(vehicle.get("reverse_lights_on"))
	var covered:=vehicle is VehicleController2D and (vehicle as VehicleController2D).road_layer<0
	var power:=snappedf((1.0 if covered else maxf(Finish.night,Finish.moisture*.42))*Finish.lamp_power,.05)
	if _ready_to_draw and not layout_changed and power==_power and next_brake==braking and next_reverse==reversing:return
	_power=power;braking=next_brake;reversing=next_reverse;_ready_to_draw=true
	queue_redraw()

func _bloom(at:Vector2,span:Vector2,tint:Color)->void:
	draw_texture_rect(Finish.texture(),Rect2(at-span*.5,span),false,tint)

func _draw()->void:
	if not _ready_to_draw:return
	var cold:=Color(.90,.94,1.0)
	for lens in _front_lenses:
		var point:Vector2=lens.point
		if _power>.02:
			var side:=signf(point.x)
			# Preserve the previous headlight distance/intensity pools, now
			# centered on the model's own actual painted lamp locations.
			_bloom(point+Vector2(side*22,-132),Vector2(160,334),Color(cold,.20*_power))
			_bloom(point+Vector2(side*5,-45),Vector2(64,144),Color(cold,.26*_power))
			if lens.evidence:
				var span:Vector2=lens.span
				_bloom(point,(span*1.55+Vector2(3,2)).clamp(Vector2(5,4),Vector2(24,19)),Color(cold,.50*_power))
		# Daylight keeps the original precise painted LED/reflector instead
		# of drawing an artificial white bar on every model.
	var red:=Color(1,.077,.026)
	var rear_brightness:=1.0 if braking else .22+.22*_power
	for lens in _rear_lenses:
		var point:Vector2=lens.point
		if lens.evidence:
			var span:Vector2=lens.span
			_bloom(point,(span*1.6+Vector2(3,2)).clamp(Vector2(5,4),Vector2(25,22)),Color(red,rear_brightness*.72))
		# Ambiguous/unpainted rear lamps receive only subtle light spill
		# outside the bumper; never fake a glowing lens across the body.
		if braking:
			_bloom(point+Vector2(0,21),Vector2(57,94),Color(red,.13+.19*_power))
		elif not lens.evidence and _power>.02:
			_bloom(point+Vector2(0,8),Vector2(15,19),Color(red,.10*_power))
	if reversing:
		# Do not paint the original red taillamp glass white. Prefer a
		# detected adjacent white housing; for unpainted bulbs emit spill.
		var lenses:=_reverse_lenses if not _reverse_lenses.is_empty() else _rear_lenses
		for lens in lenses:
			var point:Vector2=lens.point
			if not _reverse_lenses.is_empty() and lens.evidence:
				var span:Vector2=lens.span
				_bloom(point,(span*1.45+Vector2(3,2)).clamp(Vector2(5,4),Vector2(18,14)),Color(cold,.75))
			_bloom(point+Vector2(0,21),Vector2(57,94),Color(cold,.13+.19*_power))
