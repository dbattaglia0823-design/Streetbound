extends Control
## North-up vector map from the same authored archive as the playable world.
## No decorative skyline, screenshots or extra simulated world instances.
const Model=preload("res://scripts/world/coast_map_model.gd")
const Style=preload("res://scripts/ui/racing_menu_style.gd")
const CACHE_KEY: StringName = &"race_preview_map_model"
var route_m:=PackedVector2Array()
var closed:=false
var model: RefCounted
var checkpoints_m:=PackedVector2Array()
var map_bounds:=Rect2()
var map_scale:=1.0
var rendered_road_count:=0
var projected_route:=PackedVector2Array()

static func model_for(world: Node) -> RefCounted:
	if not is_instance_valid(world):
		return null
	var archive: Variant=world.get("data")
	if not archive is Dictionary or not archive.has("roads") or not archive.has("terrain"):
		return null
	if not world.has_meta(CACHE_KEY):
		world.set_meta(CACHE_KEY,Model.new(archive))
	return world.get_meta(CACHE_KEY) as RefCounted

func set_course(points: PackedVector2Array,is_loop: bool=false,map_model: RefCounted=null,gates: PackedVector2Array=PackedVector2Array()) -> void:
	route_m=points.duplicate()
	closed=is_loop
	model=map_model
	checkpoints_m=gates.duplicate()
	queue_redraw()

func _notification(what: int) -> void:
	if what==NOTIFICATION_RESIZED:
		queue_redraw()

func _project(p: Vector2) -> Vector2:
	return (p-map_bounds.position)*map_scale

func _mapped(path: PackedVector2Array) -> PackedVector2Array:
	var result:=PackedVector2Array()
	for p in path:
		result.append(_project(p))
	return result

# Clipping can leave a subpixel sliver whose projected vertices collapse
# onto one line. Never send a non-triangulable ring to the canvas.
func _draw_clipped(piece:PackedVector2Array,tint:Color)->void:
	if piece.size()<3:return
	var projected:=_mapped(piece)
	if Geometry2D.triangulate_polygon(projected).is_empty():return
	draw_colored_polygon(projected,tint)

func _draw() -> void:
	rendered_road_count=0
	projected_route.clear()
	if size.x<32.0 or size.y<32.0:
		return
	draw_rect(Rect2(Vector2.ZERO,size),Style.INK)
	var frame:=Rect2(Vector2(2,2),size-Vector2(4,4))
	var course:=route_m if route_m.size()>=2 else checkpoints_m
	if course.is_empty():
		draw_string(ThemeDB.fallback_font,Vector2(10,size.y*.5),"ROUTE UNAVAILABLE",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Style.MUTED)
		return
	var bounds:=Rect2(course[0],Vector2.ZERO)
	for p in course:
		bounds=bounds.expand(p)
	for gate in checkpoints_m:
		bounds=bounds.expand(gate)
	bounds=bounds.grow(maxf(20.0,maxf(bounds.size.x,bounds.size.y)*.09))
	map_scale=minf((frame.size.x-22.0)/maxf(1.0,bounds.size.x),(frame.size.y-24.0)/maxf(1.0,bounds.size.y))
	map_bounds=Rect2(bounds.get_center()-size*.5/map_scale,size/map_scale)
	var clip:=PackedVector2Array([map_bounds.position,map_bounds.position+Vector2(map_bounds.size.x,0),map_bounds.end,map_bounds.position+Vector2(0,map_bounds.size.y)])
	draw_rect(frame,Color("#34433d"))
	if model!=null:
		for terrain in model.terrain:
			if not map_bounds.intersects(terrain.bounds,true):continue
			var path: PackedVector2Array=terrain.path
			if path.size()<3:continue
			var tint: Color=terrain.color
			tint=tint.lerp(Color("#192229"),.48)
			for piece in Geometry2D.intersect_polygons(path,clip):
				_draw_clipped(piece,tint)
		# At neighborhood scales, show actual authored solid footprints.
		# At region scales they become subpixel; omit them instead of creating
		# thousands of redundant drawing commands for an event thumbnail.
		if map_scale>=.12:
			var seen: Dictionary={}
			for index in model.props_in(map_bounds):
				if seen.has(index):continue
				seen[index]=true
				var prop: Dictionary=model.data.props[index]
				if not bool(prop.get("solid",false)) or str(prop.kind) in ["tree","pine","palm","rock"]:continue
				var dimensions: Vector2=model.v(prop.size)
				if minf(dimensions.x,dimensions.y)*map_scale<1.5:continue
				var center: Vector2=model.v(prop.p)
				var half:=dimensions*.5
				var angle:=float(prop.angle)
				var footprint:=PackedVector2Array()
				for corner in [Vector2(-half.x,-half.y),Vector2(half.x,-half.y),half,Vector2(-half.x,half.y)]:
					footprint.append(center+corner.rotated(angle))
				for piece in Geometry2D.intersect_polygons(footprint,clip):
					_draw_clipped(piece,Color("#59615f"))
		# Road paths and true widths, with a small minimum for cartographic
		# readability. Clip centerlines in metre space to the card bounds.
		var strokes: Array[Dictionary]=[]
		for entry in model.roads:
			if not map_bounds.intersects(entry.bounds,true):continue
			for piece in Geometry2D.intersect_polyline_with_polygon(entry.path,clip):
				if piece.size()<2:continue
				var width:=clampf(float(entry.source.width)*map_scale,.9,14.0)
				strokes.append({"points":_mapped(piece),"width":width,"kind":str(entry.source.kind)})
		for stroke in strokes:
			draw_polyline(stroke.points,Color("#20282d"),float(stroke.width)+1.5,true)
		for stroke in strokes:
			var tint:=Color("#a0a8ad") if stroke.kind in ["highway","arterial","track"] else Color("#737e82")
			draw_polyline(stroke.points,tint,stroke.width,true)
		rendered_road_count=strokes.size()
	else:
		draw_string(ThemeDB.fallback_font,Vector2(8,13),"MAP UNAVAILABLE",HORIZONTAL_ALIGNMENT_LEFT,-1,9,Style.MUTED)
	# Actual guidance path, not a line fitted to an unrelated decorative map.
	projected_route=_mapped(route_m)
	if closed and projected_route.size()>2 and projected_route[0].distance_to(projected_route[-1])>.1:
		projected_route.append(projected_route[0])
	if projected_route.size()>=2:
		draw_polyline(projected_route,Color("#101318"),5.5,true)
		draw_polyline(projected_route,Style.ACCENT,2.8,true)
	for gate in checkpoints_m:
		draw_circle(_project(gate),2.5,Style.TEXT,true,-1.0,true)
	if projected_route.size()>=2:
		var start:=projected_route[0]
		var finish:=projected_route[-1]
		draw_circle(start,5.0,Style.INK,true,-1.0,true)
		draw_circle(start,3.5,Color("#43c98c"),true,-1.0,true)
		if not closed:
			draw_rect(Rect2(finish-Vector2(3,3),Vector2(6,6)),Style.TEXT)
		else:
			draw_arc(start,6.0,0,TAU,24,Style.TEXT,1.5,true)
	elif not checkpoints_m.is_empty():
		draw_string(ThemeDB.fallback_font,Vector2(8,size.y-8),"CHECKPOINTS / ROUTE UNAVAILABLE",HORIZONTAL_ALIGNMENT_LEFT,-1,9,Style.TEXT)
	# Small north indicator and edge mask keep card readable at all sizes.
	draw_string(ThemeDB.fallback_font,Vector2(size.x-14,13),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,10,Style.TEXT)
	draw_rect(Rect2(Vector2.ZERO,size),Style.EDGE,false,1.0)
