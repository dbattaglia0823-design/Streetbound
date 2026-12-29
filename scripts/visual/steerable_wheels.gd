extends Node2D
## Reusable four-wheel rig for different car silhouettes and display scales.
## Wheels follow stable axle anchors below the body; no visual curb suspension.
const WheelVisual = preload("res://scripts/visual/wheel_visual.gd")
# Explicit class dependency prevents missing global class registration on
# Godot 4.6.x cold starts (and preserves resource inspector type safety).
const AppearanceProfile = preload("res://scripts/vehicle/vehicle_appearance_profile.gd")

@export var appearance: AppearanceProfile
@export var auto_fit_to_body := true
# Legacy/manual defaults when a car does not yet have an appearance resource.
@export_range(8.0, 42.0, 0.5) var front_axle_distance := 27.0
@export_range(8.0, 42.0, 0.5) var rear_axle_distance := 27.0
@export_range(10.0, 45.0, 0.5) var half_track_width := 21.0
@export var tire_size := Vector2(6.0, 16.5)
# Narrow only the rendered tread, and move both wheel rows toward the body.
# These are visual measurements: vehicle grip, steering and collision remain untouched.
@export_range(0.40, 1.0, 0.01) var visual_tire_width_scale := 0.90
@export_range(0.50, 1.0, 0.01) var visual_tire_length_scale := 0.84
@export_range(0.65, 1.0, 0.01) var visual_track_scale := 0.88
# Extra rear-only inset to keep the back tires under the rear fenders.
@export_range(0.80, 1.0, 0.01) var rear_track_inset := 0.94
@export_range(0.5, 2.0, 0.05) var visual_steer_multiplier := 1.35
@export_range(10.0, 45.0, 1.0) var max_visual_steer_degrees := 38.0
@export_range(5.0, 40.0, 1.0) var steer_animation_speed := 20.0
# Old profile gain (1.35x) over-rotated tires, especially at full lock.
# These final safety multipliers apply even to pre-existing per-car profiles.
const GLOBAL_TRACK_INSET := 0.95
const VISUAL_STEER_GAIN := 0.76
const VISUAL_STEER_LIMIT_DEGREES := 27.0
const VISUAL_STEER_RESPONSE := 0.80

var vehicle: VehicleController2D
var front_left: Node2D
var front_right: Node2D
var rear_left: Node2D
var rear_right: Node2D
var visible_bounds := Rect2()
var _center := Vector2.ZERO
var _fitted := false
var _tread_style := ""
var _anchors: Array[Vector2] = []
var _base_points: Array[Vector2] = []
var curb_heights := PackedFloat32Array([0.0,0.0,0.0,0.0])
# Exact visible-silhouette measurement is shared per immutable art/pose,
# instead of synchronous image readback on every NPC construction.
static var _bounds_cache: Dictionary = {}


func _ready() -> void:
	vehicle = get_parent().get_parent() as VehicleController2D
	z_index = -1
	apply_appearance(appearance)


func apply_appearance(profile: AppearanceProfile) -> void:
	# Safe to call when selecting a different vehicle art asset at runtime.
	# It only changes render properties; handling, grip and collision are intact.
	appearance = profile
	var body: Sprite2D = get_parent().get_node_or_null("Sprite") as Sprite2D
	if profile != null and body != null and profile.body_texture != null:
		body.texture = profile.body_texture
		body.scale = profile.sprite_scale
		body.rotation = deg_to_rad(profile.sprite_rotation_degrees)
		body.position = profile.sprite_offset

	_fitted = false
	_anchors.clear()
	if body != null and body.texture != null:
		visible_bounds = _visible_bounds(body)
		if profile != null and visible_bounds.has_area():
			_apply_profile_layout(visible_bounds, profile)
			_fitted = true
		elif auto_fit_to_body and visible_bounds.has_area():
			_fitted = _fit_to_bounds(visible_bounds)
	if not _fitted:
		visible_bounds = Rect2()
	_sync_wheels()
	# The car body has an independent spring and must recapture the rest
	# pose whenever a different model's sprite rotation/size is applied.
	var art: Node2D = get_parent() as Node2D
	if is_instance_valid(art) and art.has_method("sync_body_rest_pose"):
		art.sync_body_rest_pose()


func _apply_profile_layout(bounds: Rect2, profile: AppearanceProfile) -> void:
	var width := bounds.size.x
	var length := bounds.size.y
	var min_width := minf(profile.minimum_tire_px.x, profile.maximum_tire_px.x)
	var max_width := maxf(profile.minimum_tire_px.x, profile.maximum_tire_px.x)
	var min_length := minf(profile.minimum_tire_px.y, profile.maximum_tire_px.y)
	var max_length := maxf(profile.minimum_tire_px.y, profile.maximum_tire_px.y)
	tire_size = Vector2(
		clampf(width * profile.tire_width_ratio, min_width, max_width) * visual_tire_width_scale,
		clampf(length * profile.tire_length_ratio, min_length, max_length) *
			visual_tire_length_scale)
	_anchors.assign([
		_anchor(bounds, profile.front_left_uv),
		_anchor(bounds, profile.front_right_uv),
		_anchor(bounds, profile.rear_left_uv),
		_anchor(bounds, profile.rear_right_uv)
	])
	visual_steer_multiplier = profile.steer_multiplier
	max_visual_steer_degrees = profile.max_visual_steer_degrees
	steer_animation_speed = profile.steer_animation_speed


func _anchor(bounds: Rect2, uv: Vector2) -> Vector2:
	return bounds.position + bounds.size * uv


func _fit_to_bounds(bounds: Rect2) -> bool:
	var extent := bounds.size
	# Kept for older car scenes which do not yet provide a profile.
	if extent.x < 23.0 or extent.x > 110.0 or extent.y < 45.0 or extent.y > 150.0:
		return false
	_center = bounds.get_center()
	tire_size = Vector2(clampf(extent.x * 0.21, 8.0, 15.0) * visual_tire_width_scale,
		clampf(extent.y * 0.235, 16.0, 26.0) *
			visual_tire_length_scale)
	half_track_width = extent.x * 0.5 - tire_size.x * 0.19
	front_axle_distance = extent.y * 0.245
	rear_axle_distance = extent.y * 0.255
	return true


static func prepare_profile(profile:AppearanceProfile)->void:
	if profile==null or profile.body_texture==null:return
	var sprite:=Sprite2D.new()
	sprite.texture=profile.body_texture
	sprite.scale=profile.sprite_scale
	sprite.rotation=deg_to_rad(profile.sprite_rotation_degrees)
	sprite.position=profile.sprite_offset
	_cached_visible_bounds(sprite)
	sprite.free()

func _visible_bounds(body:Sprite2D)->Rect2:
	return _cached_visible_bounds(body)

static func _cached_visible_bounds(body:Sprite2D)->Rect2:
	if body.texture==null:return Rect2()
	var key:=str([body.texture.get_instance_id(),body.scale,body.rotation,body.position,body.flip_h,body.flip_v,body.centered,body.offset])
	if _bounds_cache.has(key):return _bounds_cache[key]
	var result:=_measure_visible_bounds(body)
	if _bounds_cache.size()>=512:_bounds_cache.clear()
	_bounds_cache[key]=result
	return result

static func _measure_visible_bounds(body: Sprite2D) -> Rect2:
	# One-time/read-on-switch alpha scan. Trim transparent padding and respect
	# actual sprite transform, so 512px and 2048px artwork can use the same UVs.
	var image: Image = body.texture.get_image()
	if image == null or image.is_empty():
		return Rect2()
	var dimensions := image.get_size()
	var stride := maxi(2, ceili(float(maxi(dimensions.x, dimensions.y)) / 270.0))
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for y in range(0, dimensions.y, stride):
		for x in range(0, dimensions.x, stride):
			if image.get_pixel(x, y).a < 0.20:
				continue
			var px := float(dimensions.x - 1 - x) if body.flip_h else float(x)
			var py := float(dimensions.y - 1 - y) if body.flip_v else float(y)
			var source_point := Vector2(px, py)
			if body.centered:
				source_point -= Vector2(dimensions) * 0.5
			source_point += body.offset
			var local := Vector2(source_point.x * body.scale.x,
				source_point.y * body.scale.y).rotated(body.rotation) + body.position
			minimum = minimum.min(local)
			maximum = maximum.max(local)
	if not is_finite(minimum.x):
		return Rect2()
	return Rect2(minimum, maximum - minimum)


func _sync_wheels() -> void:
	# Work from a copy so repeating a vehicle swap never compounds the inset.
	var points: Array[Vector2] = _anchors.duplicate()
	if points.size() != 4:
		points = [
			Vector2(_center.x - half_track_width, _center.y - front_axle_distance),
			Vector2(_center.x + half_track_width, _center.y - front_axle_distance),
			Vector2(_center.x - half_track_width, _center.y + rear_axle_distance),
			Vector2(_center.x + half_track_width, _center.y + rear_axle_distance)
		]
	# Keep the original per-model axle Y positions and left/right asymmetry,
	# but narrow the visible track symmetrically about the car centerline.
	var center_x := visible_bounds.get_center().x if visible_bounds.has_area() else _center.x
	for i in 4:
		var point: Vector2 = points[i]
		if appearance==null or not appearance.exact_wheel_anchors:
			point.x = center_x + (point.x - center_x) * visual_track_scale * (rear_track_inset if i >= 2 else 1.0)
		point.x = center_x + (point.x - center_x) * GLOBAL_TRACK_INSET
		points[i] = point
	if not is_instance_valid(front_left):
		front_left = _make_wheel("FrontLeft", -1)
		front_right = _make_wheel("FrontRight", 1)
		rear_left = _make_wheel("RearLeft", -1)
		rear_right = _make_wheel("RearRight", 1)
	_base_points = points.duplicate()
	var wheels: Array[Node2D] = [front_left, front_right, rear_left, rear_right]
	for i in 4:
		wheels[i].position = points[i]
		wheels[i].set("tire_size", tire_size)
		wheels[i].rotation = 0.0
		wheels[i].scale = Vector2.ONE
		wheels[i].queue_redraw()
	_tread_style=""
	refresh_tread()


func refresh_tread() -> void:
	var style := vehicle.config.tire_tread_style if is_instance_valid(vehicle) and vehicle.config!=null else "street"
	if style==_tread_style or not is_instance_valid(front_left):return
	_tread_style=style
	var width_factor := 1.18 if style in ["drag","sand"] else 1.08 if style in ["drift","gravel","dirt"] else 1.04 if style=="grip" else 1.0
	for wheel in [front_left,front_right,rear_left,rear_right]:
		wheel.set("tire_size",Vector2(tire_size.x*width_factor,tire_size.y))
		wheel.set("tread_style",style)
		wheel.queue_redraw()


## Stable tyre ground-contact anchors, before the purely visual curb rise.
## Skid marks must follow these, not the animating sprite offset.
func wheel_anchor(index: int) -> Vector2:
	if index < 0 or index >= _base_points.size():
		return Vector2.ZERO
	return _base_points[index]


func set_curb_heights(_heights: PackedFloat32Array) -> void:
	# Kept as a compatibility hook. Independent tire lift looked disconnected
	# from the top-down body art; wheel positions stay on their stable anchors.
	if _base_points.size() != 4:
		return
	curb_heights = PackedFloat32Array([0.0,0.0,0.0,0.0])
	var wheels: Array[Node2D] = [front_left,front_right,rear_left,rear_right]
	for i in 4:
		wheels[i].position = _base_points[i]
		wheels[i].scale = Vector2.ONE


func _make_wheel(wheel_name: String, wheel_side: int) -> Node2D:
	var wheel := Node2D.new()
	wheel.name = wheel_name
	wheel.set_script(WheelVisual)
	wheel.set("side", wheel_side)
	add_child(wheel)
	return wheel


var tread_cycle:=0.0
func _process(delta: float) -> void:
	if not is_instance_valid(vehicle) or not is_instance_valid(front_left):
		return
	refresh_tread()
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	# Quantize tread travel and suppress aliasing at road speed.
	tread_cycle=fposmod(tread_cycle+vehicle.longitudinal_speed*dt*5.0,1.0)
	var phase:=floori(tread_cycle*4.0) if absf(vehicle.longitudinal_speed)<7.0 else 4
	for tire in [front_left,front_right,rear_left,rear_right]:
		if tire.get("phase")!=phase:
			tire.set("phase",phase)
			tire.queue_redraw()
	# The physical steering angle already includes speed limits, reversing,
	# self-centering and slip. Visual gain only makes it visible at game zoom.
	var steering_limit := deg_to_rad(minf(max_visual_steer_degrees,
		VISUAL_STEER_LIMIT_DEGREES))
	var target_angle := clampf(vehicle.steering * visual_steer_multiplier *
			VISUAL_STEER_GAIN, -steering_limit, steering_limit)
	var ease := 1.0 - exp(-steer_animation_speed * VISUAL_STEER_RESPONSE * dt)
	front_left.rotation = lerp_angle(front_left.rotation, target_angle, ease)
	front_right.rotation = lerp_angle(front_right.rotation, target_angle, ease)
	rear_left.rotation = 0.0
	rear_right.rotation = 0.0
