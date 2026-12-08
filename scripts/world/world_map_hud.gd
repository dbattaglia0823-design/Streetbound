extends CanvasLayer
## Neighborhood navigator plus a zoomable field atlas sharing cached geometry.
const Model = preload("res://scripts/world/coast_map_model.gd")
const MapView = preload("res://scripts/world/coast_map_view.gd")
const Waypoints=preload("res://scripts/world/player_waypoints.gd")
const Activities=preload("res://scripts/world/map_activity_overlay.gd")
const EnemyMarkers=preload("res://scripts/world/map_enemy_overlay.gd")
const CircularMask=preload("res://assets/ui/minimap_circle_mask.gdshader")
const MINIMAP_LOGICAL_SIZE:=Vector2i(244,244)
const MINIMAP_MIN_DENSITY:=2
const MINIMAP_MAX_DENSITY:=4
var world: Node2D
var vehicle: VehicleController2D
var races: Array[Node2D] = []
var driving_hud: CanvasLayer
var model: RefCounted
var mini: PanelContainer
var full: PanelContainer
var mini_view: Control
var mini_frame: Control
var mini_render: SubViewport
var mini_image: TextureRect
var mini_mask: ShaderMaterial
var mini_square_style: StyleBoxFlat
var mini_round_style: StyleBoxFlat
var full_view: Control
var mini_cursor: Polygon2D
var full_cursor: Polygon2D
var atlas_scale_label: Label
var large := false
var minimap_shape := "square"
var waypoints: Node
var waypoint_label: Label
var clear_waypoint_button: Button

func panel(at: Vector2, dimensions: Vector2) -> PanelContainer:
	var node := PanelContainer.new()
	node.position=at
	node.custom_minimum_size=dimensions
	var style := StyleBoxFlat.new()
	style.bg_color=Color("16302f")
	style.border_color=Color("526c61")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left=16
	style.content_margin_right=16
	style.content_margin_top=12
	style.content_margin_bottom=12
	node.add_theme_stylebox_override("panel",style)
	add_child(node)
	return node

func text(parent: Node, value: String, size := 14, color := Color("e6e6cb")) -> Label:
	var label := Label.new()
	label.text=value
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)
	return label

func button(parent: Node, title: String, callback: Callable) -> Button:
	var node := Button.new()
	node.text=title
	node.add_theme_font_size_override("font_size",14)
	node.custom_minimum_size.y=32
	node.pressed.connect(callback)
	parent.add_child(node)
	return node

func map_view(parent: Node, dimensions: Vector2, miniature: bool) -> Control:
	var node := Control.new()
	node.set_script(MapView)
	node.model=model
	node.world=world
	node.miniature=miniature
	node.process_mode=Node.PROCESS_MODE_PAUSABLE
	# Avoid briefly building/rendering an unrelated (0,0) region before
	# the first player-follow frame arrives at game startup.
	if miniature and is_instance_valid(vehicle):
		node.player_m=vehicle.global_position/20.0
		node.center_m=node.player_m
	node.custom_minimum_size=dimensions
	node.size_flags_horizontal=Control.SIZE_SHRINK_CENTER if miniature else Control.SIZE_SHRINK_BEGIN
	# When the minimap is hosted in a SubViewport (not a Container), give
	# it an explicit render size for every native child and 2D overlay.
	if miniature:
		node.size=dimensions
	parent.add_child(node)
	var activities:=Node2D.new()
	activities.set_script(Activities)
	activities.map_view=node;activities.waypoints=waypoints;activities.races=races
	for entry in world.data.get("editor_markers",[]):
		if not entry is Dictionary:
			continue
		var marker: Dictionary=entry.get("marker",entry)
		if str(marker.get("type",""))!="contract_contact" or not bool(marker.get("properties",{}).get("enabled",true)):
			continue
		activities.contacts.append(marker)
	activities.z_index=17
	node.add_child(activities);node.activity_overlay=activities
	if miniature:
		# Draw hostile dots over the roads/routes, but below the player cursor.
		# This is composited inside the same circular minimap mask.
		var enemies := Node2D.new()
		enemies.name = "MinimapEnemies"
		enemies.set_script(EnemyMarkers)
		enemies.set("map_view", node)
		enemies.set("races", races)
		enemies.z_index = 19
		node.add_child(enemies)
	return node

func _ready() -> void:
	add_to_group("streetbound_world_map_hud")
	process_mode=Node.PROCESS_MODE_ALWAYS
	# Bring the full atlas above normal driving/progression overlays so the
	# level/status popover cannot cover roads, map controls or search results.
	# The small minimap remains in the regular HUD drawing layer.
	layer=2
	model=Model.new(world.data)
	waypoints=Waypoints.new();waypoints.world=world;waypoints.player=vehicle
	waypoints.process_mode=Node.PROCESS_MODE_PAUSABLE
	add_child(waypoints)
	var world_route:=Node2D.new();world_route.set_script(Activities)
	world_route.on_map=false;world_route.waypoints=waypoints;world_route.z_index=6
	world.add_child(world_route)
	mini=panel(Vector2.ZERO,Vector2(252,252))
	# Anchor to the viewport's right edge so resizing/fullscreen keeps it
	# in the upper-right corner rather than at a fixed screen coordinate.
	mini.anchor_left=1.0
	mini.anchor_right=1.0
	mini.anchor_top=0.0
	mini.anchor_bottom=0.0
	mini.offset_left=-268.0
	mini.offset_right=-16.0
	mini.offset_top=16.0
	mini.offset_bottom=268.0
	mini_square_style=(mini.get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
	mini_square_style.set_content_margin_all(4)
	mini_square_style.set_corner_radius_all(5)
	mini_square_style.bg_color=Color("#0d2026")
	mini_square_style.border_color=Color("#6a8588")
	mini.add_theme_stylebox_override("panel",mini_square_style)
	mini_round_style=mini_square_style.duplicate()
	# Circular mode removes the full rectangular card backing so the
	# transparent corners actually show the driving world behind the map.
	mini_round_style.bg_color=Color.TRANSPARENT
	mini_round_style.border_color=Color.TRANSPARENT
	var column := VBoxContainer.new()
	mini.add_child(column)
	# A single offscreen pass composites the original, cached live-world
	# geometry, roof sprites, routes, POIs and player cursor first. Alpha-mask
	# its final texture instead of attempting child clipping at mismatched
	# z-indices (which left a rectangular map inside a circle overlay).
	mini_frame=Control.new()
	mini_frame.name="MinimapFrame"
	mini_frame.custom_minimum_size=Vector2(244,244)
	mini_frame.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
	mini_frame.mouse_filter=Control.MOUSE_FILTER_STOP
	column.add_child(mini_frame)
	mini_render=SubViewport.new()
	mini_render.name="MinimapRenderViewport"
	mini_render.size_2d_override=MINIMAP_LOGICAL_SIZE
	mini_render.size_2d_override_stretch=true
	mini_render.size=MINIMAP_LOGICAL_SIZE*MINIMAP_MIN_DENSITY
	mini_render.disable_3d=true
	mini_render.transparent_bg=false
	mini_render.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	mini_frame.add_child(mini_render)
	mini_view=map_view(mini_render,Vector2(244,244),true)
	mini_view.atlas_requested.connect(func()->void:large=true)
	mini_image=TextureRect.new()
	mini_image.name="ClippedMinimap"
	mini_image.position=Vector2.ZERO
	mini_image.size=Vector2(244,244)
	mini_image.texture=mini_render.get_texture()
	mini_image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	mini_image.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	mini_image.stretch_mode=TextureRect.STRETCH_SCALE
	mini_image.mouse_filter=Control.MOUSE_FILTER_IGNORE
	mini_mask=ShaderMaterial.new()
	mini_mask.shader=CircularMask
	mini_image.material=mini_mask
	mini_frame.add_child(mini_image)
	get_viewport().size_changed.connect(_update_minimap_resolution)
	_update_minimap_resolution()
	mini_frame.gui_input.connect(_minimap_clicked)
	mini_cursor=mini_view.cursor
	full=panel(Vector2(52,30),Vector2(1336,840))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",10)
	full.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var heading := text(header,"MORROW COAST / FIELD ATLAS",25)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button(header,"−",func():full_view.zoom_at(1/1.3,full_view.custom_minimum_size*.5))
	button(header,"+",func():full_view.zoom_at(1.3,full_view.custom_minimum_size*.5))
	button(header,"Fit region",func():full_view.fit_region())
	button(header,"Find car",func():
		full_view.focus_on(vehicle.position/20,full_view.fit_scale*5)
		full_view.follow_car=true)
	button(header,"Close [Tab]",func()->void:large=false)
	var contents := HBoxContainer.new()
	contents.add_theme_constant_override("separation",14)
	body.add_child(contents)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x=236
	contents.add_child(sidebar)
	text(sidebar,"DESTINATIONS",15,Color("c9d7b4"))
	text(sidebar,"Select a race or place to set a route.",12)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size=Vector2(236,422)
	sidebar.add_child(scroll)
	var destinations := VBoxContainer.new()
	text(destinations,"RACES",13,Color("67e4e5"))
	for race in races:
		if not is_instance_valid(race) or not bool(race.get("available")):continue
		var entry:=button(destinations,"[R] "+str(race.get("race_title")),_select_race.bind(race))
		entry.custom_minimum_size=Vector2(216,31);entry.alignment=HORIZONTAL_ALIGNMENT_LEFT
		entry.add_theme_font_size_override("font_size",12)
		entry.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		entry.tooltip_text=str(race.get("race_type"))+" · Set route to start"
	text(destinations,"PLACES",13,Color("c9d7b4"))
	for poi in world.data.pois:
		var code: String = model.poi_type(poi)
		var tag: String = {"garage":"G","workshop":"W","fuel":"F","race":"R","dealer":"D","marina":"M","view":"V"}.get(code,"•")
		var entry := button(destinations,"[%s] %s"%[tag,poi.name],func():
			waypoints.set_destination(model.v(poi.position),str(poi.name))
			full_view.focus_on(model.poi_marker_position(poi),full_view.fit_scale*5))
		entry.custom_minimum_size=Vector2(216,31)
		entry.alignment=HORIZONTAL_ALIGNMENT_LEFT
		entry.add_theme_font_size_override("font_size",12)
		entry.tooltip_text=poi.category
	scroll.add_child(destinations)
	waypoint_label=text(sidebar,"Click the map to set a waypoint.",12,Color("ffcf7d"))
	waypoint_label.custom_minimum_size.x=226
	waypoint_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	waypoint_label.max_lines_visible=3
	clear_waypoint_button=button(sidebar,"Clear waypoint",waypoints.clear_destination)
	waypoints.changed.connect(_update_waypoint_label)
	text(sidebar,"MAP DETAILS",14,Color("c9d7b4"))
	text(sidebar,"Zoom in for actual streets, buildings,\nparking, scenery and terrain.\nGenerated from this game's world.",12)
	text(sidebar,"G garage   W workshop   F fuel\nR racing   D dealer   M marina\nV viewpoint / landmark",11,Color("bfccb6"))
	var right := VBoxContainer.new()
	contents.add_child(right)
	full_view=map_view(right,Vector2(1040,704),false)
	full_view.destination_requested.connect(_map_destination)
	full_view.clear_destination_requested.connect(waypoints.clear_destination)
	full_cursor=full_view.cursor
	atlas_scale_label=text(right,"N ↑  NORTH UP  /  Wheel to zoom · Drag to pan",12)
	full_view.view_changed.connect(_update_scale)
	text(body,"TAB close · Click to set waypoint · Click a race flag to navigate · Right-click clears · Drag to pan · Wheel to zoom",12,Color("c5d0ba"))
	full.visible=false
	get_node("/root/MenuNavigation").register_scope(full,17,_controller_close_atlas)
	set_minimap_shape(minimap_shape)
	_update_scale()
	_update_waypoint_label()

func _select_race(race: Node2D) -> void:
	waypoints.set_destination(race.get("start_m"),str(race.get("race_title")))
	full_view.focus_on(race.get("start_m"),full_view.fit_scale*5)

func _map_destination(point_m: Vector2, local_point: Vector2) -> void:
	var race: Node2D=full_view.activity_overlay.race_at(local_point)
	if race!=null:
		_select_race(race)
		return
	var contact: Dictionary=full_view.activity_overlay.contact_at(local_point)
	if not contact.is_empty():
		waypoints.set_destination(Vector2(float(contact.x),float(contact.y)),
			str(contact.get("name","Contract Contact")))
	else:
		waypoints.set_destination(point_m)

func _update_waypoint_label() -> void:
	if not is_instance_valid(waypoint_label):return
	clear_waypoint_button.disabled=not waypoints.active
	if waypoints.active:
		var distance:=float(waypoints.remaining_m)
		var value:="%.1f mi"%(distance/1609.344) if distance>=160.9344 else "%.0f ft"%(distance*3.28084)
		waypoint_label.text="%s · %s\n%s"%[waypoints.destination_name,value,
			"GPS resumes after the race" if waypoints.suspended else waypoints.status]
	else:waypoint_label.text=waypoints.status if not str(waypoints.status).is_empty() else "Click the map to set a waypoint."


static func minimap_render_size(display_scale: float) -> Vector2i:
	return MINIMAP_LOGICAL_SIZE*clampi(ceili(display_scale*1.25),MINIMAP_MIN_DENSITY,MINIMAP_MAX_DENSITY)


func _update_minimap_resolution() -> void:
	if not is_instance_valid(mini_render):return
	var stretch:=get_viewport().get_stretch_transform().get_scale()
	var wanted:=minimap_render_size(maxf(stretch.x,stretch.y))
	if mini_render.size!=wanted:
		mini_render.size=wanted
		mini_render.render_target_update_mode=SubViewport.UPDATE_ONCE


func set_minimap_shape(shape: String) -> void:
	minimap_shape = "circle" if shape == "circle" else "square"
	if is_instance_valid(mini_view):
		mini_view.call("set_minimap_shape", minimap_shape)
	if is_instance_valid(mini_mask):
		mini_mask.set_shader_parameter("circle_mode", minimap_shape=="circle")
	if is_instance_valid(mini) and mini_square_style!=null and mini_round_style!=null:
		mini.add_theme_stylebox_override("panel",
			mini_round_style if minimap_shape=="circle" else mini_square_style)


func _minimap_clicked(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var click: InputEventMouseButton=event
	if click.button_index!=MOUSE_BUTTON_LEFT or not click.pressed:
		return
	# Transparent circular corners are not part of the interactive map.
	if minimap_shape=="circle" and click.position.distance_to(Vector2(122,122))>119:
		return
	mini_view.atlas_requested.emit()
	mini_frame.accept_event()


func _update_scale() -> void:
	if atlas_scale_label==null or full_view==null: return
	atlas_scale_label.text="NORTH UP    ·    %.1f× detail    ·    Scroll to zoom / drag to pan"%[full_view.pixels_per_m/full_view.fit_scale]

func _controller_close_atlas() -> void:
	large=false
	full.hide()
	get_viewport().gui_release_focus()

func _input(event: InputEvent) -> void:
	# The F1 input-capture menu no longer exists. Map toggling is only
	# gated by the pause state, which still protects Settings input.
	if event.is_action_pressed("map") and not get_tree().paused:
		large=not large
		full.visible=large
		get_viewport().set_input_as_handled()

func _active_race_navigation() -> RefCounted:
	for race in races:
		if not is_instance_valid(race):
			continue
		if str(race.get("state")) in ["countdown", "running"]:
			return race.get("navigation") as RefCounted
	return null


var minimap_fps_limit:=60
var _mini_elapsed:=0.0
var _mini_was_visible:=false
var _mini_last_limit:=-1

func _process(_dt: float) -> void:
	mini.visible=not large and not get_tree().paused
	full.visible=large and not get_tree().paused
	# UPDATE_ALWAYS still uses GPU time for a hidden SubViewport.
	if not mini.visible:
		mini_render.render_target_update_mode=SubViewport.UPDATE_DISABLED
		_mini_elapsed=0.0
	elif minimap_fps_limit<=0:
		mini_render.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	else:
		_mini_elapsed+=_dt
		if not _mini_was_visible or _mini_last_limit!=minimap_fps_limit or _mini_elapsed>=1.0/float(minimap_fps_limit):
			mini_render.render_target_update_mode=SubViewport.UPDATE_ONCE
			_mini_elapsed=fmod(_mini_elapsed,1.0/float(minimap_fps_limit))
	_mini_was_visible=mini.visible
	_mini_last_limit=minimap_fps_limit
	layer=19 if full.visible else 2
	# Keep both maps' logical state current; a hidden map can receive
	# programmatic focus/navigation requests. GPU rendering still stops
	# while hidden and the optional minimap refresh cap remains active.
	var current_course := _active_race_navigation()
	for view in [mini_view,full_view]:
		view.player_m=vehicle.global_position/20
		view.player_heading=vehicle.rotation
		if is_instance_valid(view.race_overlay):
			view.race_overlay.call("set_guidance", current_course, vehicle, current_course != null)

