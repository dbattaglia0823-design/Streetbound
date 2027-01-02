extends CanvasLayer
## Neighborhood navigator plus a zoomable field atlas sharing cached geometry.
const Model = preload("res://scripts/world/coast_map_model.gd")
const MapView = preload("res://scripts/world/coast_map_view.gd")
const Waypoints=preload("res://scripts/world/player_waypoints.gd")
const Activities=preload("res://scripts/world/map_activity_overlay.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const RaceRules=preload("res://scripts/world/authored_event_rules.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const EnemyMarkers=preload("res://scripts/world/map_enemy_overlay.gd")
const RacingStyle=preload("res://scripts/ui/racing_menu_style.gd")
const DynamicView=preload("res://scripts/ui/dynamic_event_view.gd")
var dynamic_event:Dictionary={}
var _dynamic_clock:=0.0
var _dynamic_notice:PanelContainer
var _dynamic_title:Label
var _dynamic_bonus:Label
var _dynamic_atlas_button:Button
var _dynamic_selected_id:=""
var _dynamic_hover_id:=""
var _dynamic_waypoint_id:=""
var _dynamic_waypoint_title:=""
const CircularMask=preload("res://assets/ui/minimap_circle_mask.gdshader")
const MINIMAP_LOGICAL_SIZE:=Vector2i(244,244)
const MINIMAP_MIN_DENSITY:=2
const MINIMAP_MAX_DENSITY:=4
var world: Node2D
var economy: VehicleOwnership
var marker_source: Node
var atlas_search: LineEdit
var atlas_category: OptionButton
var atlas_state: OptionButton
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
var atlas_band:=OptionButton.new()
var atlas_class:=OptionButton.new()
var atlas_focus:=OptionButton.new()
var atlas_detail:Label
var atlas_destinations: VBoxContainer
var atlas_rows: Array[Dictionary]=[]
var garage_popup:PanelContainer
var garage_popup_title:Label
var garage_popup_status:Label
var garage_popup_reason:Label
var garage_travel_button:Button
var garage_popup_identity:=""
var _garage_popup_entry:Dictionary={}
var _garage_popup_pinned:=false
var _garage_popup_hover_inside:=false
var _garage_popup_hide_at:=-1
var _garage_status_clock:=0.0
var _garage_pending_id:=""
var _garage_request_error:=""
var _garage_request_error_until:=0
var _connected_marker_source:Node
var _atlas_was_open:=false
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
var atlas_close_button:Button
var atlas_control_hint:Label
var large := false
var minimap_shape := "square"
var detailed_minimap:=false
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

func map_view(parent: Node, dimensions: Vector2, miniature: bool, force_native_detail:=false) -> Control:
	var node := Control.new()
	node.set_script(MapView)
	node.model=model
	node.world=world
	node.miniature=miniature
	node.detailed_minimap=miniature and (detailed_minimap or force_native_detail)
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
	# Read the same persisted option before constructing the minimap so the
	# default path never creates native mirror chunks even at startup.
	var config:=ConfigFile.new()
	if config.load("user://streetbound_pause_settings.cfg")==OK:
		detailed_minimap=bool(config.get_value("settings","detailed_minimap",false))
	if get_tree().has_meta("streetbound_test_native_minimap"):
		detailed_minimap=true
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
	# One owner samples the local car and prepares the map pose before the
	# SubViewport update request. The independent atlas and pause map keep
	# their normal processing.
	mini_view.set_process(false)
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
	var heading := text(header,str(world.data.get("name","Streetbound")).to_upper()+" / FIELD ATLAS",25)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button(header,"−",func():full_view.zoom_at(1/1.3,full_view.custom_minimum_size*.5))
	button(header,"+",func():full_view.zoom_at(1.3,full_view.custom_minimum_size*.5))
	button(header,"Fit region",func():full_view.fit_region())
	button(header,"Find car",func():
		full_view.focus_on(vehicle.position/20,full_view.fit_scale*5)
		full_view.follow_car=true)
	atlas_close_button=button(header,"Close",_controller_close_atlas)
	var contents := HBoxContainer.new()
	contents.add_theme_constant_override("separation",14)
	body.add_child(contents)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x=236
	contents.add_child(sidebar)
	text(sidebar,"DESTINATIONS",15,Color("c9d7b4"))
	text(sidebar,"Search and filter locations. Click to set GPS.",12)
	atlas_search=LineEdit.new()
	atlas_search.placeholder_text="Find a destination..."
	sidebar.add_child(atlas_search)
	atlas_search.text_changed.connect(func(_value: String):_filter_atlas())
	atlas_category=OptionButton.new()
	for category in ["All","Races","Contracts","Garages","Services","Travel","Places","Dealerships","Championships","In rotation","Limited-time"]:atlas_category.add_item(category)
	sidebar.add_child(atlas_category)
	atlas_category.item_selected.connect(func(_index: int):_filter_atlas())
	atlas_state=OptionButton.new()
	for state in ["All statuses","Available / owned","Locked / for sale","Completed"]:atlas_state.add_item(state)
	sidebar.add_child(atlas_state)
	atlas_state.item_selected.connect(func(_index: int):_filter_atlas())
	var filters:=HBoxContainer.new()
	sidebar.add_child(filters)
	for options in [[atlas_band,["Band"]+Loot.NAMES],[atlas_class,["Class"]+Loot.GRADES],[atlas_focus,["Part"]+preload("res://scripts/vehicle/upgrade_parts.gd").SLOTS]]:
		var field:OptionButton=options[0]
		field.fit_to_longest_item=false
		field.custom_minimum_size.x=76
		field.add_theme_font_size_override("font_size",11)
		for value in options[1]:field.add_item(value)
		filters.add_child(field)
		field.item_selected.connect(func(_index:int):_filter_atlas())
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size=Vector2(236,250)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	sidebar.add_child(scroll)
	atlas_destinations=VBoxContainer.new()
	atlas_destinations.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(atlas_destinations)
	waypoint_label=text(sidebar,"Click the map to set a waypoint.",12,Color("ffcf7d"))
	waypoint_label.custom_minimum_size.x=226
	waypoint_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	waypoint_label.max_lines_visible=3
	clear_waypoint_button=button(sidebar,"Clear waypoint",waypoints.clear_destination)
	waypoints.changed.connect(_update_waypoint_label)
	atlas_detail=text(sidebar,"Select a destination for rewards and requirements.",12,Color("c5d0ba"))
	atlas_detail.custom_minimum_size.x=226
	atlas_detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	atlas_detail.max_lines_visible=9
	var right := VBoxContainer.new()
	contents.add_child(right)
	full_view=map_view(right,Vector2(1040,704),false)
	full_view.destination_requested.connect(_map_destination)
	full_view.clear_destination_requested.connect(waypoints.clear_destination)
	full_view.clear_destination_requested.connect(_hide_garage_popup)
	full_view.gui_input.connect(_atlas_map_input)
	full_view.mouse_exited.connect(_schedule_garage_popup_hide)
	_build_garage_popup()
	full_cursor=full_view.cursor
	atlas_scale_label=text(right,"N ↑  NORTH UP  /  Wheel to zoom · Drag to pan",12)
	full_view.view_changed.connect(_update_scale)
	atlas_control_hint=text(body,"",12,Color("c5d0ba"))
	_update_atlas_controls()
	full.visible=false
	get_node("/root/MenuNavigation").register_scope(full,17,_controller_close_atlas)
	set_minimap_shape(minimap_shape)
	_update_scale()
	_update_waypoint_label()
	_build_dynamic_notice()
	_poll_dynamic_event()
	_refresh_atlas()

func _build_dynamic_notice()->void:
	if not is_instance_valid(driving_hud) or not is_instance_valid(driving_hud.get("status_host")):return
	_dynamic_notice=PanelContainer.new()
	_dynamic_notice.name="LimitedTimeEventNotice"
	_dynamic_notice.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_dynamic_notice.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	_dynamic_notice.custom_minimum_size.x=300
	var skin:=RacingStyle.surface(Color("#15191fe8"),DynamicView.BONUS_COLOR,4)
	skin.border_width_left=3
	skin.set_content_margin_all(7)
	_dynamic_notice.add_theme_stylebox_override("panel",skin)
	var body:=VBoxContainer.new()
	body.mouse_filter=Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation",2)
	_dynamic_notice.add_child(body)
	_dynamic_title=text(body,"",14,DynamicView.BONUS_COLOR)
	_dynamic_title.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_dynamic_title.clip_text=true
	_dynamic_title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	_dynamic_bonus=text(body,"",13,RacingStyle.TEXT)
	_dynamic_bonus.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_dynamic_bonus.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_dynamic_bonus.custom_minimum_size.x=282
	driving_hud.status_host.add_child(_dynamic_notice)
	driving_hud.status_host.move_child(_dynamic_notice,mini(1,driving_hud.status_host.get_child_count()-1))
	_dynamic_notice.hide()

func _current_dynamic_snapshot()->Dictionary:
	var world_id:=str(world.data.get("editor_world_id",""))
	if not DynamicView.supports_world(world_id):return {}
	var director:=get_tree().get_first_node_in_group("dynamic_events")
	if not is_instance_valid(director) or not director.has_method("snapshot"):return {}
	return DynamicView.normalized(director.call("snapshot"),world_id,Vector2(world.data.size[0],world.data.size[1]))

func _dynamic_signature(row:Dictionary)->Array:
	return [row.get("id",""),row.get("state",""),row.get("name",""),row.get("position_m"),row.get("layer"),row.get("heat"),row.get("kind","")]

func _poll_dynamic_event()->void:
	var previous:=dynamic_event
	dynamic_event=_current_dynamic_snapshot()
	var changed:=_dynamic_signature(previous)!=_dynamic_signature(dynamic_event)
	if changed and str(previous.get("id",""))!=str(dynamic_event.get("id","")):
		# A bonus GPS pin expires only if it is still the selected live pin;
		# unrelated personal waypoints and ordinary markers stay intact.
		if not _dynamic_waypoint_id.is_empty() and waypoints.active and waypoints.destination_name==_dynamic_waypoint_title and waypoints.destination_m==previous.get("position_m"):
			waypoints.clear_destination()
		_dynamic_waypoint_id=""
		_dynamic_waypoint_title=""
		_dynamic_selected_id=""
		_dynamic_hover_id=""
		if is_instance_valid(atlas_detail):
			if dynamic_event.is_empty() and atlas_detail.text.begins_with("LIMITED-TIME"):
				atlas_detail.text="Bonus event expired. Ordinary events remain available."
			elif not dynamic_event.is_empty() and (atlas_detail.text.begins_with("LIMITED-TIME") or atlas_detail.text.begins_with("Bonus event expired")):
				atlas_detail.text="New limited-time event available. Select the amber marker."
	for view in [mini_view,full_view]:
		if is_instance_valid(view) and is_instance_valid(view.activity_overlay):
			view.activity_overlay.dynamic_event=dynamic_event
			if changed:view.activity_overlay.queue_redraw()
	if changed and full.visible:_refresh_atlas()
	_update_dynamic_notice()
	_update_dynamic_atlas_text()

func _update_dynamic_notice()->void:
	if not is_instance_valid(_dynamic_notice):return
	var navigation:=get_node_or_null("/root/MenuNavigation")
	var blocked:=get_tree().paused or large or (is_instance_valid(navigation) and bool(navigation.blocks_driving()))
	_dynamic_notice.visible=not dynamic_event.is_empty() and not blocked
	if dynamic_event.is_empty():return
	_dynamic_title.text="LIVE • %s • HEAT %d"%[DynamicView.status(dynamic_event),dynamic_event.heat]
	_dynamic_bonus.text="%s: %s
+50%% cash / driver XP / car XP / rep
Better parts • Open map to track"%[DynamicView.kind_text(dynamic_event),str(dynamic_event.name)]

func _dynamic_atlas_row()->Dictionary:
	if dynamic_event.is_empty():return {}
	var row:=_atlas_row(DynamicView.title(dynamic_event),"Races" if dynamic_event.kind=="race" else "Contracts","available" if dynamic_event.state=="available" else "locked",dynamic_event.position_m,dynamic_event.layer,DynamicView.detail(dynamic_event))
	row.dynamic_event_id=dynamic_event.id
	return row

func _update_dynamic_atlas_text()->void:
	if dynamic_event.is_empty():return
	if is_instance_valid(_dynamic_atlas_button):
		_dynamic_atlas_button.text="[!] "+DynamicView.status(dynamic_event)+" • "+str(dynamic_event.name)
		_dynamic_atlas_button.tooltip_text=DynamicView.detail(dynamic_event)
	if _dynamic_selected_id==dynamic_event.id or _dynamic_hover_id==dynamic_event.id:
		atlas_detail.text="LIMITED-TIME • "+DynamicView.detail(dynamic_event)

func _select_dynamic_entry(entry:Dictionary)->void:
	# Fresh authoritative snapshot at click, even between 2Hz UI updates.
	var live:=_current_dynamic_snapshot()
	if live.is_empty() or live.id!=entry.get("dynamic_event_id",""):
		_poll_dynamic_event()
		return
	_dynamic_selected_id=live.id
	_dynamic_waypoint_id=live.id
	_dynamic_waypoint_title=DynamicView.title(live)
	waypoints.set_destination(live.position_m,_dynamic_waypoint_title,live.layer)
	full_view.focus_on(live.position_m,full_view.fit_scale*5)
	atlas_detail.text="LIMITED-TIME • "+DynamicView.detail(live)
	waypoint_label.tooltip_text=DynamicView.detail(live)
	_hide_garage_popup()

func _select_race(race: Node2D) -> void:
	waypoints.set_destination((race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")),str(race.get("race_title")),int(race.get("interaction_layer")) if race.get("interaction_layer")!=null else 0)
	full_view.focus_on((race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")),full_view.fit_scale*5)

func _map_destination(point_m: Vector2, local_point: Vector2) -> void:
	if bool(full_view.activity_overlay.get("atlas_mode")):
		var entry: Dictionary=_garage_entry_at(local_point)
		if entry.is_empty():entry=full_view.activity_overlay.atlas_entry_at(local_point)
		if not entry.is_empty():
			if not str(entry.get("marker_id","")).is_empty() and str(entry.category)=="Garages":
				_dynamic_selected_id=""
				_dynamic_hover_id=""
				_dynamic_waypoint_id=""
				# Map icon click pins the card without changing pan or zoom.
				waypoints.set_destination(entry.point,str(entry.title),int(entry.layer))
				atlas_detail.text=str(entry.state).capitalize()+" · "+str(entry.detail)
				_show_garage_popup(entry,true,true)
			else:_select_atlas_entry(entry)
		else:
			_dynamic_selected_id=""
			_dynamic_hover_id=""
			_dynamic_waypoint_id=""
			_hide_garage_popup()
			waypoints.set_destination(point_m)
		return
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

func _atlas_row(title: String,category: String,state: String,point: Vector2,layer: int,detail: String) -> Dictionary:
	return {"title":title,"category":category,"state":state,"point":point,"layer":layer,"detail":detail}

func _refresh_atlas() -> void:
	if not is_instance_valid(atlas_destinations):return
	atlas_rows.clear()
	var world_id:=str(world.data.get("editor_world_id",str(preload("res://scripts/world/world_publication.gd").current().id)))
	var authored_names: Dictionary={}
	for race in races:
		if not is_instance_valid(race) or not bool(race.get("available")):continue
		var title:=str(race.get("race_title"))
		var state: String="available"
		var detail:=str(race.get("race_type"))
		var layer:=0
		if race.get("definition") is Dictionary:
			var definition: Dictionary=race.get("definition")
			authored_names[str(definition.get("id",""))]=true
			var lock: String=str(race.call("_lock_reason")) if race.has_method("_lock_reason") else RaceRules.lock_reason(definition,economy,world_id)
			if is_instance_valid(economy) and economy.completed_event_count(RaceRules.event_key(world_id,str(definition.id)))>0:state="completed"
			elif not lock.is_empty():state="locked"
			detail+=" | $%d | Driver level %d"%[int(definition.get("reward_cash",0)),int(definition.get("required_player_level",1))]
			if not lock.is_empty():detail+=" | "+lock
			if not definition.get("points",[]).is_empty():layer=ObjectiveLayer.point_layer(definition.get("signup",definition.points[0]))
		atlas_rows.append(_atlas_row(title,"Races",state,(race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")),layer,detail))
		if race.get("definition") is Dictionary:_activity(race.get("definition"),"race",world_id)
	# Online authored races are not instantiated as local race controllers.
	# These are local career/navigation previews, not admission promises.
	for definition in world.data.get("editor_races",[]):
		if authored_names.has(str(definition.get("id",""))) or definition.get("points",[]).is_empty():continue
		var point: Dictionary=definition.get("signup",definition.points[0])
		var lock:=RaceRules.lock_reason(definition,economy,world_id)
		var state: String="completed" if is_instance_valid(economy) and economy.completed_event_count(RaceRules.event_key(world_id,str(definition.id)))>0 else "locked" if not lock.is_empty() else "available"
		atlas_rows.append(_atlas_row(str(definition.name),"Races",state,Vector2(float(point.x),float(point.y)),ObjectiveLayer.point_layer(point),"Career preview | $%d | Driver level %d | %s"%[int(definition.get("reward_cash",0)),int(definition.get("required_player_level",1)),lock]))
		_activity(definition,"race",world_id)
	var markers: Array=marker_source.get("markers") if is_instance_valid(marker_source) else world.data.get("editor_markers",[])
	for entry in markers:
		if not entry is Dictionary:continue
		var marker: Dictionary=entry.get("marker",entry)
		var info: Dictionary=marker.get("properties",{})
		if not bool(info.get("enabled",true)) or not marker.has("x") or not marker.has("y"):continue
		var kind:=str(marker.get("type",""))
		var name:=str(marker.get("name",kind))
		var point:=Vector2(float(marker.x),float(marker.y))
		var layer:=ObjectiveLayer.marker_layer(marker)
		var state: String="available" if MarkerRules.unlocked(marker,economy,world_id) else "locked"
		if kind=="garage":
			var status: String=economy.garage_status(world_id,marker) if is_instance_valid(economy) else "unavailable"
			var detail: String="%s | %s | Level %d | %s"%[str(info.get("garage_tier","starter")).capitalize(),VehicleOwnership.dollars(int(info.get("garage_price",0))),int(info.get("garage_required_level",1)),status.replace("_"," ")]
			var row:=_atlas_row(name,"Garages","available" if status=="owned" else "locked",point,layer,detail)
			row.marker_id=str(marker.get("id",""))
			atlas_rows.append(row)
		elif kind=="contract_contact":
			for offer in info.get("offers",[]):
				var job_state:=state
				var key:=world_id+"::"+str(marker.id)+"_"+str(offer.id)
				var lock: String=""
				var director: Node=marker_source.get("contracts") if is_instance_valid(marker_source) else null
				if is_instance_valid(director):lock=str(director.call("offer_lock_reason",marker,offer))
				elif is_instance_valid(economy) and (economy.player_level()<int(offer.get("required_player_level",1)) or economy.underground_reputation<ContractRules.required_rep(offer)):lock="Career requirement"
				if is_instance_valid(economy) and int(economy.completed_driving_contracts.get(key,0))>0:job_state="completed"
				elif not lock.is_empty():job_state="locked"
				var reward: Dictionary=ContractRules.configured_reward(str(offer.kind),offer)
				var detail: String="%s | %s | up to %s | Heat %d | %s"%[name,str(offer.get("difficulty","rookie")).capitalize(),VehicleOwnership.dollars(int(reward.get("cash",0))),ContractRules.configured_wanted(str(offer.kind),offer),lock]
				atlas_rows.append(_atlas_row(str(offer.title),"Contracts",job_state,point,layer,detail))
				_activity(offer,"job",world_id)
				if is_instance_valid(economy):atlas_rows[-1].detail+=" · %d clears"%economy.completed_driving_contracts.get(key,0)
		elif kind=="contract":
			atlas_rows.append(_atlas_row(name,"Contracts",state,point,layer,str(info.get("contract_kind","courier")).capitalize()))
		elif kind in ["fuel","dealership","fast_travel","home","custom"]:
			var category: String="Travel" if kind=="fast_travel" else "Services" if kind in ["fuel","dealership"] else "Places"
			atlas_rows.append(_atlas_row(name,category,state,point,layer,kind.capitalize()))
	for poi in world.data.get("pois",[]):
		var code: String=model.poi_type(poi)
		var category: String="Garages" if code=="garage" else "Services" if code in ["fuel","dealer","workshop"] else "Places"
		var point: Vector2=model.v(poi.position)
		var duplicate:=false
		for row in atlas_rows:
			if row.category==category and (row.point as Vector2).distance_to(point)<60.0:duplicate=true;break
		if not duplicate:atlas_rows.append(_atlas_row(str(poi.name),category,"available",point,0,str(poi.category)))
	atlas_rows.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return str(a.title).naturalnocasecmp_to(str(b.title))<0)
	var live_row:=_dynamic_atlas_row()
	if not live_row.is_empty():atlas_rows.push_front(live_row)
	var rotation:Array=atlas_rows.filter(func(row):return row.get("rotation",false) and row.state!="locked")
	if not rotation.is_empty() and is_instance_valid(economy):
		var turn:=int(economy.workshop.races)+int(economy.workshop.jobs)
		rotation[turn%rotation.size()].featured=true
	_filter_atlas()

func _activity(info:Dictionary,group:String,world_id:String)->void:
	var row:Dictionary=atlas_rows.back()
	var kind:=str(info.get("kind",info.get("competition","")))
	var rank:=Loot.band(info,kind)
	row.band=Loot.NAMES[rank]
	row.grade=info.get("recommended_grade",["E","D","C","B","A"][rank])
	row.slots=Loot.favored(Loot.focus(info,kind)) if info.get("loot_max",4)>0 else []
	row.rotation=info.get("rotation_enabled",true) and info.get("repeatable",true)
	row.detail+="\n"+Loot.preview(info,kind,group=="race")
	if not info.has("recommended_grade"):row.detail+=" · Suggested "+row.grade
	if group=="race":
		var points:Array=info.get("points",[])
		var meters:=0.0
		for i in range(1,points.size()+int(info.get("mode")=="circuit")):
			var a:Dictionary=points[i-1]
			var b:Dictionary=points[i%points.size()]
			meters+=Vector2(a.x,a.y).distance_to(Vector2(b.x,b.y))
		row.detail+="\n~%d s at 20 m/s · %d XP"%[ceili(meters*info.get("laps",1)/20),info.get("reward_player_xp",0)]
		if is_instance_valid(economy):
			var key:=RaceRules.event_key(world_id,str(info.id))
			row.detail+=" · %d clears"%economy.completed_event_count(key)
			if economy.workshop.records.has(key):row.detail+=" · PB %.2fs"%(economy.workshop.records[key]*.001)
	else:row.detail+=" · Level %d"%info.get("required_player_level",1)
	if is_instance_valid(economy) and economy.tour.active in VehicleOwnership.Series.TEMPLATES:
		var title:String=economy.tour.active
		row.series=VehicleOwnership.Series.next_step(economy.tour,title) in [group,kind] and rank>=VehicleOwnership.Series.TEMPLATES[title].get("rank",0)

	if is_instance_valid(economy) and info.has("series_name") and VehicleOwnership.Series.valid_stage(info):
		var map_key:=VehicleOwnership.Series.stage_key(world_id,info)
		var next:=1+int(economy.tour.progress.get(map_key,0))
		var ready:bool=next==int(info.series_step)
		row.series=ready or row.get("series",false)
		row.detail+="\n%s   %d/%d   %s   %d titles"%[info.series_name,info.series_step,info.series_length,"NEXT" if ready else "Need stage %d"%next,economy.tour.wins.get(map_key,0)]

func _filter_atlas() -> void:
	if not is_instance_valid(atlas_destinations) or not is_instance_valid(full_view):return
	for child in atlas_destinations.get_children():
		atlas_destinations.remove_child(child);child.queue_free()
	var category:=atlas_category.get_item_text(atlas_category.selected)
	var query:=atlas_search.text.strip_edges().to_lower()
	var status: String=["","available","locked","completed"][atlas_state.selected]
	var filtered: Array[Dictionary]=[]
	_dynamic_atlas_button=null
	for row in atlas_rows:
		if category=="Limited-time":
			if not row.has("dynamic_event_id"):continue
		elif category=="Dealerships":
			if row.category!="Services" or "dealer" not in str(row.detail).to_lower():continue
		elif category=="Championships":
			if not row.get("series",false):continue
		elif category=="In rotation":
			if not row.get("featured",false):continue
		elif category!="All" and row.category!=category:continue
		if atlas_band.selected>0 and row.get("band")!=atlas_band.get_item_text(atlas_band.selected):continue
		if atlas_class.selected>0 and row.get("grade")!=atlas_class.get_item_text(atlas_class.selected):continue
		if atlas_focus.selected>0 and atlas_focus.get_item_text(atlas_focus.selected) not in row.get("slots",[]):continue
		if not status.is_empty() and row.state!=status:continue
		if not query.is_empty() and query not in (str(row.title)+" "+str(row.detail)).to_lower():continue
		filtered.append(row)
		var label: String="!" if row.has("dynamic_event_id") else {"Races":"R","Contracts":"C","Garages":"G","Services":"S","Travel":"T","Places":"P"}[row.category]
		var entry:=button(atlas_destinations,"[%s] %s"%[label,str(row.title)],_select_atlas_entry.bind(row))
		entry.custom_minimum_size=Vector2(216,31)
		entry.alignment=HORIZONTAL_ALIGNMENT_LEFT
		entry.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		entry.add_theme_font_size_override("font_size",12)
		entry.add_theme_color_override("font_color",Color("#e0b875") if row.state=="locked" else Color("#9bd49d") if row.state=="completed" else Color("#e6e6cb"))
		entry.tooltip_text=str(row.state).capitalize()+" | "+str(row.detail)
		if row.has("dynamic_event_id"):
			_dynamic_atlas_button=entry
			entry.add_theme_color_override("font_color",DynamicView.BONUS_COLOR)
	_update_dynamic_atlas_text()
	full_view.activity_overlay.atlas_mode=true
	full_view.activity_overlay.atlas_entries=filtered
	full_view.activity_overlay.queue_redraw()
	if is_instance_valid(garage_popup) and garage_popup.visible and not filtered.any(func(row):return str(row.get("marker_id",""))==garage_popup_identity):
		_hide_garage_popup()

func _select_atlas_entry(entry: Dictionary) -> void:
	if entry.has("dynamic_event_id"):
		_select_dynamic_entry(entry)
		return
	_dynamic_selected_id=""
	_dynamic_hover_id=""
	_dynamic_waypoint_id=""
	waypoints.set_destination(entry.point,str(entry.title),int(entry.layer))
	full_view.focus_on(entry.point,full_view.fit_scale*5)
	waypoint_label.tooltip_text=str(entry.detail)
	atlas_detail.text=str(entry.state).capitalize()+" · "+str(entry.detail)
	if str(entry.category)=="Garages" and not str(entry.get("marker_id","")).is_empty():
		_show_garage_popup(entry,true,true)
	else:_hide_garage_popup()

## Interactive card above the map ink; unlike a native tooltip it stays
## available when the mouse enters the card or focuses its real button.
func _build_garage_popup() -> void:
	garage_popup=PanelContainer.new()
	garage_popup.name="AtlasGaragePopup"
	garage_popup.z_index=35
	garage_popup.mouse_filter=Control.MOUSE_FILTER_STOP
	garage_popup.custom_minimum_size.x=280
	var skin:=RacingStyle.surface(RacingStyle.INK,RacingStyle.EDGE,6)
	skin.set_content_margin_all(12)
	skin.border_width_top=3
	skin.border_color=RacingStyle.ACCENT
	garage_popup.add_theme_stylebox_override("panel",skin)
	full_view.add_child(garage_popup)
	var box:=VBoxContainer.new()
	box.add_theme_constant_override("separation",6)
	box.mouse_filter=Control.MOUSE_FILTER_IGNORE
	garage_popup.add_child(box)
	garage_popup_title=Label.new()
	garage_popup_title.name="GarageName"
	garage_popup_title.custom_minimum_size.x=256
	garage_popup_title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	garage_popup_title.add_theme_font_size_override("font_size",18)
	garage_popup_title.add_theme_color_override("font_color",RacingStyle.TEXT)
	box.add_child(garage_popup_title)
	garage_popup_status=Label.new()
	garage_popup_status.name="GarageOwnership"
	garage_popup_status.add_theme_font_size_override("font_size",14)
	box.add_child(garage_popup_status)
	garage_popup_reason=Label.new()
	garage_popup_reason.name="GarageTravelReason"
	garage_popup_reason.custom_minimum_size.x=256
	garage_popup_reason.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	garage_popup_reason.add_theme_color_override("font_color",RacingStyle.MUTED)
	garage_popup_reason.add_theme_font_size_override("font_size",13)
	box.add_child(garage_popup_reason)
	garage_travel_button=Button.new()
	garage_travel_button.name="AtlasGarageFastTravel"
	garage_travel_button.text="FAST TRAVEL"
	garage_travel_button.custom_minimum_size=Vector2(256,43)
	RacingStyle.button(garage_travel_button,true,15)
	garage_travel_button.pressed.connect(_atlas_fast_travel)
	box.add_child(garage_travel_button)
	garage_popup.mouse_entered.connect(func():_garage_popup_hover_inside=true;_garage_popup_hide_at=-1)
	garage_popup.mouse_exited.connect(func():_garage_popup_hover_inside=false;_schedule_garage_popup_hide())
	# The child button must also cancel a delayed icon-to-card hide.
	garage_travel_button.mouse_entered.connect(func():_garage_popup_hover_inside=true;_garage_popup_hide_at=-1)
	garage_travel_button.mouse_exited.connect(func():_garage_popup_hover_inside=false;_schedule_garage_popup_hide())
	garage_popup.hide()

func _garage_entry_at(at:Vector2) -> Dictionary:
	var nearest:Dictionary={}
	var gap:=15.0
	for row in full_view.activity_overlay.atlas_entries:
		if str(row.get("category",""))!="Garages" or str(row.get("marker_id","")).is_empty():continue
		var distance:float=(full_view.activity_overlay.mapped(row.point) as Vector2).distance_to(at)
		if distance<gap:nearest=row;gap=distance
	return nearest

func _atlas_map_input(event:InputEvent) -> void:
	if not full.visible or not _garage_pending_id.is_empty():return
	if event is InputEventMouseMotion:
		if full_view.dragging:
			_hide_garage_popup()
			return
		var entry:=_garage_entry_at((event as InputEventMouseMotion).position)
		var live_entry:Dictionary=full_view.activity_overlay.atlas_entry_at(event.position)
		_dynamic_hover_id=str(live_entry.get("dynamic_event_id","")) if entry.is_empty() else ""
		if not _dynamic_hover_id.is_empty():_update_dynamic_atlas_text()
		if not entry.is_empty():
			if not _garage_popup_pinned or str(entry.marker_id)!=garage_popup_identity:_show_garage_popup(entry,false,false)
		elif garage_popup.visible and not Rect2(garage_popup.position,garage_popup.size).grow(4).has_point(event.position):
			_schedule_garage_popup_hide()

func _schedule_garage_popup_hide() -> void:
	if not _garage_popup_pinned and _garage_pending_id.is_empty() and _garage_popup_hide_at<0:
		_garage_popup_hide_at=Time.get_ticks_msec()+280

func _hide_garage_popup() -> void:
	if not is_instance_valid(garage_popup):return
	garage_popup.hide()
	garage_popup_identity=""
	_garage_popup_entry={}
	_garage_popup_pinned=false
	_garage_popup_hover_inside=false
	_garage_popup_hide_at=-1
	_garage_request_error=""

func _show_garage_popup(entry:Dictionary,pinned:bool,focus_action:bool) -> void:
	var identity:=str(entry.get("marker_id",""))
	if identity.is_empty() or not is_instance_valid(marker_source):return
	if not _garage_pending_id.is_empty() and identity!=_garage_pending_id:return
	if identity!=garage_popup_identity:
		_garage_request_error=""
		_garage_request_error_until=0
	garage_popup_identity=identity
	_garage_popup_entry=entry
	_garage_popup_pinned=pinned
	_garage_popup_hide_at=-1
	garage_popup.show()
	_refresh_garage_popup()
	_position_garage_popup()
	if focus_action and garage_travel_button.visible and not garage_travel_button.disabled:
		garage_travel_button.grab_focus()

func _position_garage_popup() -> void:
	if not is_instance_valid(garage_popup) or not garage_popup.visible or _garage_popup_entry.is_empty():return
	var at:Vector2=full_view.activity_overlay.mapped(_garage_popup_entry.point)
	var bounds:Vector2=full_view.size
	if not Rect2(Vector2.ZERO,bounds).has_point(at):
		_hide_garage_popup();return
	var wanted:Vector2=garage_popup.get_combined_minimum_size()
	garage_popup.size=wanted
	var x:=at.x+12.0
	if x+wanted.x>bounds.x:x=at.x-wanted.x-12.0
	garage_popup.position=Vector2(clampf(x,0,maxf(0.0,bounds.x-wanted.x)),clampf(at.y-20.0,0,maxf(0.0,bounds.y-wanted.y)))

func _refresh_garage_popup() -> void:
	if not is_instance_valid(garage_popup) or not garage_popup.visible or not is_instance_valid(marker_source):return
	var status:Dictionary=marker_source.call("owned_travel_status",garage_popup_identity)
	garage_popup_title.text=str(_garage_popup_entry.get("title","Garage"))
	garage_popup_status.text=str(status.get("status","Unavailable")).to_upper()
	var eligible:=bool(status.get("eligible",false))
	garage_popup_status.add_theme_color_override("font_color",RacingStyle.POSITIVE if str(status.get("status",""))=="Owned" else RacingStyle.ACCENT)
	var pending:=_garage_pending_id==garage_popup_identity
	garage_popup_reason.text=str(status.get("reason","")) if not eligible or pending else "Arrive parked at this garage."
	if not _garage_request_error.is_empty() and Time.get_ticks_msec()<_garage_request_error_until:
		garage_popup_reason.text=_garage_request_error
	garage_travel_button.visible=eligible or pending
	garage_travel_button.disabled=not eligible or pending
	garage_travel_button.text="CHECKING WITH HOST..." if pending else "FAST TRAVEL"

func _atlas_fast_travel() -> void:
	if not full.visible or garage_popup_identity.is_empty() or not _garage_pending_id.is_empty() or not is_instance_valid(marker_source):return
	var identity:=garage_popup_identity
	var result:Dictionary=marker_source.call("request_owned_garage_travel",identity)
	match str(result.get("status","rejected")):
		"accepted":_controller_close_atlas()
		"pending":
			_garage_pending_id=identity
			_garage_popup_pinned=true
			_refresh_garage_popup()
		_:
			_garage_request_error=str(result.get("reason","Travel unavailable."))
			_garage_request_error_until=Time.get_ticks_msec()+4000
			_refresh_garage_popup()

func _atlas_travel_completed(identity:String,accepted:bool,reason:String) -> void:
	if identity!=_garage_pending_id:return
	_garage_pending_id=""
	if accepted:
		if large:_controller_close_atlas()
	elif garage_popup_identity==identity:
		_garage_request_error=reason
		_garage_request_error_until=Time.get_ticks_msec()+4000
		_refresh_garage_popup()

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


func set_detailed_minimap(value:bool)->void:
	# Dedicated QA of the optional native renderer uses its actual entry path.
	if get_tree().has_meta("streetbound_test_native_minimap"):value=true
	if detailed_minimap==value:return
	detailed_minimap=value
	if is_instance_valid(mini_view):mini_view.set_detailed_minimap(value)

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

func _update_atlas_controls()->void:
	if not is_instance_valid(atlas_close_button) or not is_instance_valid(atlas_control_hint):return
	var controls:=get_node_or_null("/root/Controls")
	var shortcut:String=controls.shortcut_hint("map",true) if is_instance_valid(controls) else ""
	# Escape and the controller's fixed Back controls remain reachable even
	# if the map action is unbound, shared with a text field, or remapped.
	var close:="Close [Esc / B]"
	if atlas_close_button.text!=close:atlas_close_button.text=close
	var help:="Esc / controller B close"
	if not shortcut.is_empty():help+=" · Map shortcut: "+shortcut
	help+=" · Hover garage icon to travel · Click destination for GPS · Right-click clears · Drag / wheel"
	if atlas_control_hint.text!=help:atlas_control_hint.text=help


func _controller_close_atlas() -> void:
	_hide_garage_popup()
	large=false
	full.hide()
	get_viewport().gui_release_focus()

func _input(event: InputEvent) -> void:
	if get_tree().paused or not is_instance_valid(full):return
	var key:=event as InputEventKey
	var escape:=is_instance_valid(key) and key.pressed and not key.echo and (key.keycode==KEY_ESCAPE or key.physical_keycode==KEY_ESCAPE)
	var map_pressed:=event.is_action_pressed("map")
	if not escape and not map_pressed:return
	var navigation:=get_node_or_null("/root/MenuNavigation")
	var scope:Dictionary=navigation.active_scope() if is_instance_valid(navigation) else {}
	var owns_atlas:bool=large and full.visible and (scope.is_empty() or scope.root.get_ref()==full)
	# Leave modal menus alone even in multiplayer, where the tree isn't
	# paused. A focused native popup must also retain its own Back action.
	if not scope.is_empty() and not owns_atlas:return
	if owns_atlas:
		for field:OptionButton in [atlas_category,atlas_state,atlas_band,atlas_class,atlas_focus]:
			if is_instance_valid(field) and field.get_popup().visible:return
	if is_instance_valid(key):
		if not key.pressed or key.echo:return
		if owns_atlas and escape:
			_controller_close_atlas()
			get_viewport().set_input_as_handled()
			return
		# Let the search field receive ordinary text (including a remapped
		# map key). Tab is explicitly retained as a non-text map shortcut.
		var focused:=get_viewport().gui_get_focus_owner()
		if owns_atlas and ((focused is LineEdit and focused.editable) or (focused is TextEdit and focused.editable)) and key.keycode!=KEY_TAB and key.physical_keycode!=KEY_TAB:return
	if not map_pressed:return
	# Keep fixed controller navigation usable when a player maps the
	# atlas action to A, B, the D-pad, shoulder buttons or the left stick.
	if owns_atlas and event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_A,JOY_BUTTON_B,JOY_BUTTON_START,JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT,JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:return
	if owns_atlas and event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:return
	# An atlas click, right-click, or scroll always belongs to its UI. A
	# user who binds Map to one of these can close it with Esc or Close.
	if owns_atlas and event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]:return
	if owns_atlas:_controller_close_atlas()
	else:
		large=true
		full.show()
		_update_atlas_controls()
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
	# SubViewport UPDATE_DISABLED alone does not stop child CPU callbacks.
	# Suspend both invisible map trees; the visible map keeps live overlays.
	mini_view.process_mode=Node.PROCESS_MODE_PAUSABLE if mini.visible else Node.PROCESS_MODE_DISABLED
	full_view.process_mode=Node.PROCESS_MODE_PAUSABLE if full.visible else Node.PROCESS_MODE_DISABLED
	_dynamic_clock+=_dt
	if _dynamic_clock>=.5:
		_dynamic_clock=0.0
		_poll_dynamic_event()
	elif is_instance_valid(_dynamic_notice) and (large or get_tree().paused):
		_dynamic_notice.hide()
	if is_instance_valid(marker_source) and marker_source!=_connected_marker_source:
		_connected_marker_source=marker_source
		marker_source.owned_travel_completed.connect(_atlas_travel_completed)
	if full.visible and not _atlas_was_open:
		_refresh_atlas()
		_update_atlas_controls()
	if not full.visible and garage_popup.visible:_hide_garage_popup()
	if full.visible and garage_popup.visible:
		if _garage_popup_hide_at>=0 and Time.get_ticks_msec()>=_garage_popup_hide_at and not _garage_popup_hover_inside and not _garage_popup_pinned:
			_hide_garage_popup()
		else:
			_garage_status_clock+=_dt
			if _garage_status_clock>=.16:
				_garage_status_clock=0.0
				_refresh_garage_popup()
			_position_garage_popup()
	_atlas_was_open=full.visible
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
	if mini.visible:
		mini_view.call("update_view_pose")

