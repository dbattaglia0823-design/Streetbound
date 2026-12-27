extends Control
## A clipped, smoothly translated cartographic viewport with bounded detail caches.
signal view_changed
signal destination_requested(point_m: Vector2, local_point: Vector2)
signal clear_destination_requested
signal atlas_requested
const Ink = preload("res://scripts/world/coast_map_ink.gd")
const Scale = preload("res://scripts/world/coast_map_scale.gd")
const RaceGuidance = preload("res://scripts/world/race_guidance.gd")
var model: RefCounted
var world: MorrowCoast
var ink: Node2D
var cursor: Polygon2D
var scale_bar: Node2D
var race_overlay: Node2D
var center_m := Vector2.ZERO
var pixels_per_m := 0.15
var fit_scale := 0.15
var miniature := false
var detailed_minimap:=false
var minimap_shape := "square"
var minimap_border: Line2D
var follow_car := false
var dragging := false
var player_m := Vector2.ZERO
var player_heading := 0.0
var _drag_distance:=0.0
var activity_overlay: Node2D

func _draw() -> void:
	# This is the *source* for the minimap texture: keep the real street,
	# scenery and vehicle layers rectangular here. The final display texture
	# is circularly alpha-masked in world_map_hud.gd, after every child z-layer
	# has been composited, so neither absolute-z chunks nor UI markers leak.
	var extent := size if size.x > 0.0 and size.y > 0.0 else custom_minimum_size
	draw_rect(Rect2(Vector2.ZERO, extent), Color("a3b789"))


func set_minimap_shape(shape: String) -> void:
	minimap_shape = "circle" if shape == "circle" else "square"
	# Rely on the offscreen texture's final mask, not CanvasItem child
	# clipping (which cannot reliably crop the absolute-z world mirror).
	clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
	if is_instance_valid(minimap_border):
		minimap_border.visible = false
	if is_instance_valid(scale_bar):
		scale_bar.set("circular", miniature and minimap_shape == "circle")
		scale_bar.queue_redraw()
	queue_redraw()


func _ready() -> void:
	# UI positions are calculated in rendered frame time; inheriting world
	# physics interpolation makes the static art and markers drift apart.
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	clip_contents=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	_make_ink()
	race_overlay = Node2D.new()
	race_overlay.name = "RaceMapRoute"
	race_overlay.set_script(RaceGuidance)
	race_overlay.set("on_map", true)
	race_overlay.set("map_view", self)
	race_overlay.z_index=18
	add_child(race_overlay)
	cursor=Polygon2D.new()
	cursor.polygon=PackedVector2Array([Vector2(0,-9),Vector2(6,6),Vector2(0,3),Vector2(-6,6)])
	cursor.color=Color("f6c36e")
	cursor.z_index=20
	var outline := Line2D.new()
	outline.points=PackedVector2Array([Vector2(0,-10),Vector2(7,7),Vector2(0,4),Vector2(-7,7),Vector2(0,-10)])
	outline.default_color=Color("233f40")
	outline.width=2
	cursor.add_child(outline)
	add_child(cursor)
	scale_bar=Node2D.new()
	scale_bar.set_script(Scale)
	scale_bar.dimensions=custom_minimum_size
	scale_bar.z_index=21
	add_child(scale_bar)
	scale_bar.visible = not miniature
	if miniature:
		# Border is drawn by the final mask shader, not on the unmasked
		# world chunks. Keep the documented shape and move the compass.
		set_minimap_shape(minimap_shape)
	fit_scale=minf(custom_minimum_size.x/model.extent.x,custom_minimum_size.y/model.extent.y)*.95
	if miniature:
		pixels_per_m=custom_minimum_size.x/460.0
	else:
		pixels_per_m=fit_scale
		center_m=model.extent*.5
	redraw_map()

func _make_ink()->void:
	ink=Node2D.new()
	ink.set_script(Ink)
	ink.model=model
	ink.world=world
	ink.miniature=miniature
	ink.lightweight=miniature and not detailed_minimap
	# Map background is drawn by this Control at z=0. The actual streamed
	# world mirror is absolute z=1, its road/scenery goes up to z=8, and
	# atlas ink labels live at z=15 so they cannot be hidden behind roofs.
	ink.z_index=15
	add_child(ink)

func set_detailed_minimap(value:bool)->void:
	if not miniature or detailed_minimap==value:return
	detailed_minimap=value
	if is_instance_valid(ink):
		remove_child(ink)
		ink.queue_free()
	_make_ink()
	move_child(ink,0)
	redraw_map()

func redraw_map(motion_rebase:=false) -> void:
	if ink==null: return
	ink.configure(center_m,pixels_per_m,custom_minimum_size,motion_rebase)
	scale_bar.ppm=pixels_per_m
	scale_bar.queue_redraw()
	view_changed.emit()

func focus_on(point: Vector2, scale_value := -1.0) -> void:
	follow_car=false
	center_m=point.clamp(Vector2.ZERO,model.extent)
	if scale_value>0: pixels_per_m=clampf(scale_value,fit_scale,fit_scale*18)
	redraw_map()

func fit_region() -> void:
	follow_car=false
	center_m=model.extent*.5
	pixels_per_m=fit_scale
	redraw_map()

func zoom_at(factor: float, mouse: Vector2) -> void:
	var before := center_m+(mouse-custom_minimum_size*.5)/pixels_per_m
	pixels_per_m=clampf(pixels_per_m*factor,fit_scale,fit_scale*18)
	center_m=(before-(mouse-custom_minimum_size*.5)/pixels_per_m).clamp(Vector2.ZERO,model.extent)
	follow_car=false
	redraw_map()

func _gui_input(event: InputEvent) -> void:
	if miniature:
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:atlas_requested.emit()
		accept_event();return
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP and event.pressed: zoom_at(1.3,event.position)
		elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN and event.pressed: zoom_at(1/1.3,event.position)
		elif event.button_index==MOUSE_BUTTON_LEFT:
			var was_dragging:=dragging
			dragging=event.pressed
			if event.pressed:
				follow_car=false;_drag_distance=0
			elif was_dragging and _drag_distance<7:
				destination_requested.emit(center_m+(event.position-custom_minimum_size*.5)/pixels_per_m,event.position)
		elif event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
			dragging=false;clear_destination_requested.emit()
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		_drag_distance+=event.relative.length()
		center_m=(center_m-event.relative/pixels_per_m).clamp(Vector2.ZERO,model.extent)
		_update_translation()
		view_changed.emit()
		accept_event()

func _input(event: InputEvent) -> void:
	if dragging and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed and not get_global_rect().has_point(event.position):
		dragging=false

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT:dragging=false

func _process(_dt: float) -> void:
	update_view_pose()

func update_view_pose() -> void:
	if miniature or follow_car: center_m=player_m
	_update_translation()
	if cursor!=null:
		cursor.position=(player_m-center_m)*pixels_per_m+custom_minimum_size*.5
		cursor.rotation=player_heading
		cursor.visible=Rect2(Vector2.ZERO,custom_minimum_size).grow(8).has_point(cursor.position)
	# All map layers translate against one logical center, including the
	# slower-changing route/marker draw lists.
	if is_instance_valid(activity_overlay):activity_overlay.call("sync_projection")
	if is_instance_valid(race_overlay):race_overlay.call("sync_projection")

func _update_translation() -> void:
	if ink==null: return
	ink.position=(ink.center-center_m)*pixels_per_m
	if ink.lightweight:ink.project_tiles(center_m)
	var overview := not miniature and pixels_per_m<.35
	if not overview:
		var drift: Vector2 = (center_m-ink.center)*pixels_per_m
		if absf(drift.x)>70 or absf(drift.y)>70: redraw_map(miniature)
