extends Control
## Native equivalent of the browser builder's click-to-navigate minimap.
## The static map ink and moving camera outline have independent draw
## invalidation. A viewport texture stays live as a texture reference;
## it does not require rebuilding the minimap's draw commands every frame.
var editor
var static_draw_count := 0
var camera_draw_count := 0
var _static_state: Array = []
var _camera_state: Array = []
var _skin_resource: StyleBoxFlat
var _camera_ink: Control

class CameraInk extends Control:
	var minimap
	func _draw() -> void:
		if is_instance_valid(minimap):
			minimap._paint_camera(self)

func _ready() -> void:
	name="BuilderMiniMap";mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	tooltip_text="Click or drag to navigate the map"
	_skin_resource=_skin()
	var overlay:=CameraInk.new()
	overlay.name="CameraInk"
	overlay.minimap=self
	overlay.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_camera_ink=overlay
	set_process(true)

func _drawable() -> bool:
	if not is_instance_valid(editor) or not is_instance_valid(editor.overview_renderer) or not is_instance_valid(editor.authoring):return false
	return not editor.authoring.doc.is_empty() and editor.authoring.doc.has("world")

func _process(_dt: float) -> void:
	if not is_instance_valid(editor) or not editor.active or not is_visible_in_tree() or not _drawable():
		# A later activation or source load must paint even if the logical
		# map happens to have the same revision/extent as before.
		_static_state=[]
		_camera_state=[]
		return
	var overview=editor.overview_renderer
	var view_id: int=overview.viewport.get_instance_id() if is_instance_valid(overview.viewport) else 0
	var doc: Dictionary=editor.authoring.doc
	var flags: Dictionary=editor.layer_flags
	# Only scalar context and the session's monotonic edit revision.
	# Never hash or copy a dense map's source arrays in the frame loop.
	var next_static: Array=[
		size,extent_m(),editor.authoring.get_instance_id(),editor.authoring.edit_revision,
		str(doc.get("name","")),bool(editor.map_switcher.custom),str(editor.map_switcher.current_file),
		editor.source_ready,str(editor.source_revision),str(editor.loaded_world_sha),
		overview.get_instance_id(),view_id,
		bool(flags.get("terrain",true)),bool(flags.get("roads",true)),bool(flags.get("scenery",true)),
		bool(flags.get("markers",true)),bool(flags.get("grid",false)),
		editor.road_selection_layer,editor.isolate_road_layer,editor.lock_other_roads
	]
	var static_changed:=next_static!=_static_state
	if static_changed:
		_static_state=next_static
		queue_redraw()
	# Use the actual viewport canvas transform rather than only camera
	# position: zoom, offset, pan, resize and side-panel layout all affect
	# the exact on-map camera rectangle.
	var next_camera: Array=[editor.get_viewport().get_canvas_transform(),editor.canvas_rect,size,extent_m()]
	if static_changed or next_camera!=_camera_state:
		_camera_state=next_camera
		if is_instance_valid(_camera_ink):_camera_ink.queue_redraw()

func map_rect() -> Rect2:
	if not _drawable():return Rect2()
	var extent: Vector2=extent_m()
	var area:=size-Vector2(12,24)
	if extent.x<=0.0 or extent.y<=0.0 or area.x<=0.0 or area.y<=0.0:return Rect2()
	var fitted:=extent*minf(area.x/extent.x,area.y/extent.y)
	return Rect2(Vector2(6,18)+(area-fitted)*.5,fitted)

func _draw() -> void:
	static_draw_count+=1
	if _skin_resource==null:_skin_resource=_skin()
	draw_style_box(_skin_resource,Rect2(Vector2.ZERO,size))
	if not _drawable():return
	var rect:=map_rect()
	if not rect.has_area():return
	var extent:=extent_m()
	if editor.map_switcher.custom:
		draw_rect(rect,Color("#7e9c70"))
		for region in editor.authoring.doc.regions:
			var polygon:=PackedVector2Array()
			for p in region.points:polygon.append(rect.position+Vector2(p.x,p.y)/extent*rect.size)
			if not Geometry2D.triangulate_polygon(polygon).is_empty():draw_colored_polygon(polygon,Color("#417f94") if region.biome in ["lake","ocean"] else Color("#b5b69c"))
		for road in editor.authoring.doc.roads:
			var line:=PackedVector2Array()
			for p in road.points:line.append(rect.position+Vector2(p.x,p.y)/extent*rect.size)
			if line.size()>1:draw_polyline(line,Color("#45545b"),1.5)
	elif is_instance_valid(editor.overview_renderer.viewport):
		draw_texture_rect(editor.overview_renderer.viewport.get_texture(),rect,false)
	for race in editor.authoring.doc.get("races",[]):
		if race.points.is_empty():continue
		var signup:Dictionary=race.get("signup",race.points[0])
		var start:=Vector2(signup.x,signup.y)
		draw_circle(rect.position+start/extent*rect.size,3,Color("#4ee8dc"))
	draw_string(ThemeDB.fallback_font,Vector2(7,12),str(editor.authoring.doc.name).left(24),HORIZONTAL_ALIGNMENT_LEFT,-1,10,Color("#eaf0f7"))

func _paint_camera(ink: Control) -> void:
	camera_draw_count+=1
	if not _drawable() or not editor.active:return
	var rect:=map_rect()
	if not rect.has_area():return
	var world_px: Vector2=extent_m()*20.0
	var a: Vector2=editor._event_world_position(editor.canvas_rect.position)/world_px
	var b: Vector2=editor._event_world_position(editor.canvas_rect.end)/world_px
	var camera_rect:=Rect2(rect.position+a*rect.size,(b-a)*rect.size).intersection(rect)
	ink.draw_rect(camera_rect,Color("#f4a667"),false,1.5)

func extent_m() -> Vector2:
	return Vector2(editor.authoring.doc.world.width,editor.authoring.doc.world.height) if editor.map_switcher.custom else editor.overview_renderer.extent_m

func _skin() -> StyleBoxFlat:
	var style:=StyleBoxFlat.new();style.bg_color=Color("#0b111a")
	style.border_color=Color("#41536a");style.set_border_width_all(1);style.set_corner_radius_all(6)
	return style

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		navigate(event.position);accept_event()
	elif event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
		navigate(event.position);accept_event()

func navigate(at: Vector2) -> void:
	var rect:=map_rect()
	if not rect.has_area():return
	var uv:=((at-rect.position)/rect.size).clamp(Vector2.ZERO,Vector2.ONE)
	editor.editor_camera.global_position=uv*extent_m()*20.0
	editor._update_view(true)
