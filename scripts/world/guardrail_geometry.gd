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


## Artwork only: stationary posts are five metres apart along the complete
## path, not restarted at every densely sampled auto-rail vertex. Physics
## continues to use the original path, widths and chunk ownership.
const ART_POST_SPACING_PX:=5.0*PPM

static func art_post_segments(points:PackedVector2Array,width_px:float,phase_px:float=0.0,scale_axes:Vector2=Vector2.ONE)->PackedVector2Array:
	var lines:=PackedVector2Array()
	var phase:=fposmod(phase_px,ART_POST_SPACING_PX)
	var station:=0.0
	var next_post:=0.0 if phase<.02 or ART_POST_SPACING_PX-phase<.02 else ART_POST_SPACING_PX-phase
	for i in range(1,points.size()):
		var first:=points[i-1];var delta:=points[i]-first
		var local_length:=delta.length()
		var length:=(delta*scale_axes).length()
		if local_length<.001 or length<.001:continue
		var forward:=delta/local_length;var normal:=Vector2(-forward.y,forward.x)
		# An exact endpoint belongs to the following span, never both.
		while next_post<station+length-.02:
			var at:=first+delta*(maxf(0.0,next_post-station)/length)
			lines.append(at-normal*width_px*.65);lines.append(at+normal*width_px*.65)
			next_post+=ART_POST_SPACING_PX
		station+=length
	return lines

## The compiler splits long generated runs into 100-point props, sharing a
## real endpoint. Continue the visual post phase across those splits only;
## a real opening begins a new phase. This metadata is derived in memory,
## never baked into maps or consulted by collision geometry.
static func auto_art_post_phases(props:Array,terminal_ends:Dictionary={})->Dictionary:
	var result:Dictionary={}
	terminal_ends.clear()
	var groups:Dictionary={}
	for prop:Dictionary in props:
		if str(prop.get("kind",""))!="guardrail":continue
		var id:=str(prop.get("authoring_id",""))
		if not id.begins_with("prop-auto-rail-"):continue
		var split:=id.rfind("-")
		var serial:=id.substr(split+1)
		if split<0 or not serial.is_valid_int():continue
		var group:=id.substr(0,split)
		if not groups.has(group):groups[group]=[]
		groups[group].append({"serial":int(serial),"prop":prop})
	for entries in groups.values():
		entries.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return int(a.serial)<int(b.serial))
		var previous_end:=Vector2.INF
		var previous_serial:=-2
		var previous_id:=""
		var first_id:=""
		var first_start:=Vector2.INF
		var phase:=0.0
		for record:Dictionary in entries:
			var prop:Dictionary=record.prop
			var path:=runtime_path_m(prop)
			if path.size()<2:continue
			var id:=str(prop.authoring_id)
			var contiguous:=int(record.serial)==previous_serial+1 and previous_end.is_finite() and previous_end.distance_to(path[0])<=.02
			terminal_ends[id]=Vector2i(0 if contiguous else 1,1)
			if contiguous:
				var previous:Vector2i=terminal_ends[previous_id]
				terminal_ends[previous_id]=Vector2i(previous.x,0)
			else:phase=0.0
			if first_id.is_empty():first_id=id;first_start=path[0]
			result[id]=phase
			var length:=0.0
			for i in range(1,path.size()):length+=path[i-1].distance_to(path[i])*PPM
			phase=fposmod(phase+length,ART_POST_SPACING_PX)
			previous_end=path[-1];previous_serial=int(record.serial);previous_id=id
		# A closed run has no physical terminal at the wrap, even if the
		# compiler split it into several contiguous art props.
		if not first_id.is_empty() and first_start.distance_to(previous_end)<=.02:
			var first_flags:Vector2i=terminal_ends[first_id]
			terminal_ends[first_id]=Vector2i(0,first_flags.y)
			var final_flags:Vector2i=terminal_ends[previous_id]
			terminal_ends[previous_id]=Vector2i(final_flags.x,0)
	_mark_touching_art_ends(props,terminal_ends)
	return result

static func art_id(prop:Dictionary)->String:
	return str(prop.get("editor_source_id",prop.get("authoring_id","")))

## Explicitly authored continuous pieces (including grade transitions) may
## also share physical endpoints. Derive visual terminal continuity only;
## never join paths, advance post phases, or merge distinct road grades.
static func _mark_touching_art_ends(props:Array,ends:Dictionary)->void:
	const CELL:=.02
	var buckets:Dictionary={}
	for prop:Dictionary in props:
		if str(prop.get("kind",""))!="guardrail":continue
		var id:=art_id(prop)
		if id.is_empty():continue
		var path:=runtime_path_m(prop)
		if path.size()<2:continue
		if not ends.has(id):ends[id]=Vector2i.ONE
		if path[0].distance_to(path[-1])<=CELL:
			ends[id]=Vector2i.ZERO
			continue
		var grade_mask:=collision_mask_for(prop)
		if grade_mask==0:continue
		var axes:Array=prop.get("guardrail_scale",[1.0,1.0])
		var width:=float(prop.get("guardrail_width",.65))*maxf(absf(float(axes[0])),absf(float(axes[1])))
		for side in 2:
			var tip:=path[0] if side==0 else path[-1]
			var inward:=Vector2.ZERO
			for i in range(1,path.size()):
				var delta:Vector2=(path[i] if side==0 else path[path.size()-1-i])-tip
				if delta.length_squared()>.000001:
					inward=delta.normalized();break
			if inward==Vector2.ZERO:continue
			var cell:=Vector2i(floori(tip.x/CELL),floori(tip.y/CELL))
			for y in range(-1,2):
				for x in range(-1,2):
					for other:Dictionary in buckets.get(cell+Vector2i(x,y),[]):
						if other.id==id or (grade_mask&int(other.grade))==0 or absf(width-float(other.width))>.05:continue
						if tip.distance_to(other.tip)>CELL or inward.dot(other.inward)>.85:continue
						var flags:Vector2i=ends[id];flags[side]=0;ends[id]=flags
						var paired:Vector2i=ends[other.id];paired[int(other.side)]=0;ends[other.id]=paired
			if not buckets.has(cell):buckets[cell]=[]
			buckets[cell].append({"id":id,"side":side,"tip":tip,"inward":inward,"grade":grade_mask,"width":width})

## Art-only blunt terminal plates. Keep them inset on the actual path so
## neither the existing barrier width nor either real opening is obscured.
static func art_terminal_segments(points:PackedVector2Array,width_px:float,ends:Vector2i)->PackedVector2Array:
	var lines:=PackedVector2Array()
	if points.size()<2 or points[0].distance_to(points[-1])<=.001:return lines
	for side in 2:
		if ends[side]==0:continue
		var tip:=points[0] if side==0 else points[-1]
		for i in range(1,points.size()):
			var inside:=points[i] if side==0 else points[points.size()-1-i]
			var delta:=inside-tip
			var length:=delta.length()
			if length<.001:continue
			var forward:=delta/length
			var normal:=Vector2(-forward.y,forward.x)
			var at:=tip+forward*minf(width_px*.20,length*.40)
			lines.append(at-normal*width_px*.31)
			lines.append(at+normal*width_px*.31)
			break
	return lines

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
