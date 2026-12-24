extends RefCounted
## Solid, editable guardrail paths. Authored coordinates are metres; all
## physics shapes are created in the same 20 px/m frame as VehicleController2D.
const PPM := 20.0
const MAX_COLLISION_SPAN_M := 8.0
const MIN_WIDTH_M := 0.35
const MAX_WIDTH_M := 2.5
const Elevation=preload("res://scripts/world/road_elevation.gd")

## Raised manual rails carry one physical layer, or two adjacent layers at
## a ramp's band transition. Legacy/auto rails deliberately omit the key.
## Negative tunnel walls retain their separate terrain-cut system.
static func valid_layers(raw:Variant)->bool:
	if not raw is Array or raw.size()<1 or raw.size()>2:return false
	var prior:=-1
	for value in raw:
		if not (value is int or value is float) or not is_finite(float(value)) or float(value)!=floorf(float(value)) or int(value)<0 or int(value)>Elevation.MAX_LAYER:return false
		if prior>=0 and int(value)!=prior+1:return false
		prior=int(value)
	return true

## Explicit artwork-only elevation for the ground-contact portion of a
## raised ramp. It may never move rail collision to another level.
static func valid_art_layer(layers:Variant,art:Variant)->bool:
	if not valid_layers(layers) or not (art is int or art is float) or not is_finite(float(art)) or float(art)!=floorf(float(art)):return false
	var maximum:=int(layers[-1])
	return int(art)>=maximum and int(art)<=mini(maximum+1,Elevation.MAX_LAYER)

static func layers_for(prop:Dictionary)->Array:
	var raw:Variant=prop.get("guardrail_layers",[0])
	return raw if valid_layers(raw) else []

static func collision_mask_for(prop:Dictionary,ground_bits:int=1)->int:
	var mask:=0
	for layer in layers_for(prop):
		mask|=Elevation.collision_bits(ground_bits,float(layer)*Elevation.HEIGHT_M)
	return mask

static func artwork_layer(prop:Dictionary)->int:
	var layers:=layers_for(prop)
	if layers.is_empty():return -1
	if prop.has("guardrail_art_layer"):
		if not prop.has("guardrail_layers") or not valid_art_layer(layers,prop.guardrail_art_layer):return -1
		return int(prop.guardrail_art_layer)
	return int(layers[-1])

static func artwork_z(prop:Dictionary)->int:
	var layer:=artwork_layer(prop)
	return 6+16*maxi(layer,0)



static func runtime_path_m(prop: Dictionary) -> PackedVector2Array:
	var path := PackedVector2Array()
	var center_raw: Array = prop.get("p",[0.0,0.0])
	if center_raw.size()!=2:
		return path
	var center := Vector2(float(center_raw[0]),float(center_raw[1]))
	var angle := float(prop.get("angle",0.0))
	var axes: Array=prop.get("guardrail_scale",[1.0,1.0])
	if axes.size()!=2:
		return path
	var scale_axes := Vector2(float(axes[0]),float(axes[1]))
	for point in prop.get("guardrail_points",[]):
		if not point is Array or point.size()!=2:
			return PackedVector2Array()
		path.append(center + (Vector2(float(point[0]),float(point[1])) *
			scale_axes).rotated(angle))
	return path


static func collision_shapes(body: StaticBody2D, world_points_m: PackedVector2Array,
		width_m: float, origin_m: Vector2 = Vector2.ZERO,
		chunk_bounds_m: Rect2 = Rect2(), editor_id: String = "") -> int:
	if world_points_m.size()<2 or width_m<0.05 or width_m>12.5:
		return 0
	var created := 0
	for segment in range(1,world_points_m.size()):
		var first: Vector2 = world_points_m[segment-1]
		var last: Vector2 = world_points_m[segment]
		var segment_m := last-first
		var length_m := segment_m.length()
		if length_m < 0.05:
			continue
		# Individual spans have a unique midpoint owner in streamed chunks;
		# no 200m-long static collider wakes up in a distant loaded cell.
		var sections := maxi(1,ceili(length_m/MAX_COLLISION_SPAN_M))
		for part in sections:
			var a := first.lerp(last,float(part)/float(sections))
			var b := first.lerp(last,float(part+1)/float(sections))
			var middle := (a+b)*0.5
			if chunk_bounds_m.has_area() and not chunk_bounds_m.has_point(middle):
				continue
			var shape := RectangleShape2D.new()
			# Tiny overlap makes adjacent spans behave as one solid rail.
			shape.size = Vector2(a.distance_to(b)+0.04,width_m)*PPM
			var collider := CollisionShape2D.new()
			collider.shape = shape
			collider.position = (middle-origin_m)*PPM
			collider.rotation = (b-a).angle()
			if not editor_id.is_empty():
				collider.set_meta("draft_prop_id",editor_id)
				collider.set_meta("editor_prop_key","authored:"+editor_id)
			body.add_child(collider)
			created += 1
	return created
