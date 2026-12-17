extends CanvasLayer
@onready var online_session: Node = get_node_or_null("/root/OnlineSession")
## Drive-in garage selection. In Morrow Coast the player must park inside
## Laurel Motor House; proving ground keeps unrestricted testing access.
# Explicit script dependency: class_name lookups are not reliable before Godot imports.
const OwnershipModel = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const InteractionSpeed=preload("res://scripts/world/interaction_speed.gd")
var player: VehicleController2D
var driving_hud: CanvasLayer
var pause_menu: CanvasLayer
var garage: Node2D
var inventory: OwnershipModel
var _access_clock := 0.0
var overlay: Control
var launch_button: Button
var scroll: ScrollContainer
var grid: GridContainer
var search: LineEdit
var title_label: Label
var spotlight: Dictionary={}
var gallery: HBoxContainer
var cards: Array[Dictionary] = []
var _rendered_ids: Array[String] = []
var _thumb_cache: Dictionary = {}
var _thumb_clock := 0.0
var _paused_by_selector := false
var _online_input_lock:=false
var _prior_external_input:=false


func _ready() -> void:
	name = "VehicleSelector"
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	launch_button = Button.new()
	launch_button.name = "OpenVehicleSelector"
	launch_button.text = "GARAGE  [ G ]"
	launch_button.position = Vector2(410.0, 24.0)
	launch_button.custom_minimum_size = Vector2(330.0, 42.0)
	RacingStyle.button(launch_button,true,16)
	launch_button.pressed.connect(open_hub)
	add_child(launch_button)
	overlay = Control.new()
	overlay.name = "VehicleCatalogOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var backdrop := ColorRect.new()
	backdrop.color = RacingStyle.INK
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(backdrop)
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 35)
	frame.add_theme_constant_override("margin_right", 35)
	frame.add_theme_constant_override("margin_top", 25)
	frame.add_theme_constant_override("margin_bottom", 25)
	overlay.add_child(frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 13)
	frame.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	var name_label := Label.new()
	name_label.text = "GARAGE  /  MY COLLECTION"
	name_label.add_theme_font_size_override("font_size", 32)
	name_label.add_theme_color_override("font_color",RacingStyle.ACCENT)
	name_label.clip_text=true
	name_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(name_label)
	var close := Button.new()
	close.name = "CloseVehicleSelector"
	close.text = "BACK TO DRIVING   [ ESC ]"
	RacingStyle.button(close,false,15)
	close.pressed.connect(close_menu)
	heading.add_child(close)
	var stripe := ColorRect.new()
	stripe.color=RacingStyle.ACCENT
	stripe.custom_minimum_size.y=3
	stripe.mouse_filter=Control.MOUSE_FILTER_IGNORE
	column.add_child(stripe)
	var help := Label.new()
	help.text = "Owned vehicles only. Race to level cars; part rarity unlocks at car LV 10 / 20 / 30 / 40 / 50."
	help.add_theme_font_size_override("font_size", 14)
	help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color",RacingStyle.MUTED)
	column.add_child(help)
	search = LineEdit.new()
	search.name = "VehicleSearch"
	search.placeholder_text = "Search manufacturer or model"
	search.custom_minimum_size.y = 39
	RacingStyle.field(search)
	search.text_changed.connect(_apply_filter)
	column.add_child(search)
	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 13)
	column.add_child(title_label)
	gallery=HBoxContainer.new()
	gallery.size_flags_vertical=Control.SIZE_EXPAND_FILL
	gallery.add_theme_constant_override("separation",14)
	column.add_child(gallery)
	spotlight=RacingStyle.vehicle_spotlight(gallery,"VEHICLE SPOTLIGHT")
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.name = "VehicleScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	gallery.add_child(scroll)
	grid = GridContainer.new()
	grid.name = "VehicleGrid"
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	# Defer card creation until someone actually enters the garage.
	overlay.visible = false
	get_node("/root/MenuNavigation").register_scope(overlay,16,close_menu)
	get_viewport().size_changed.connect(_layout_grid)
	_layout_grid()
	_update_garage_access()
	if is_instance_valid(inventory):
		inventory.changed.connect(_refresh_owned_cars)


func _ensure_owned_cards() -> void:
	var available: Array[Dictionary] = []
	var current_ids: Array[String] = []
	for entry in Catalog.all():
		if is_instance_valid(inventory) and not inventory.owns(str(entry.id)):
			continue
		available.append(entry)
		current_ids.append(str(entry.id))
	if current_ids == _rendered_ids:
		return
	for card in cards:
		var old_button: Button = card.button
		grid.remove_child(old_button)
		old_button.queue_free()
	cards.clear()
	for entry in available:
		_create_card(entry)
	_rendered_ids = current_ids


func _create_card(entry: Dictionary) -> void:
	var button := Button.new()
	button.name = "Car_" + str(entry.id).replace("-", "_")
	button.custom_minimum_size = Vector2(210, 224)
	RacingStyle.button(button,false,15)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.tooltip_text = "%s  |  %.0f kg  |  %.0f HP  |  %s\n%s  |  %s  |  HEALTH %d" % [
		str(entry.display_name),float(entry.mass_kg),
		float(entry.power_kw)*1.34102,str(entry.drivetrain),
		Catalog.reference_label(entry),str(entry.get("reference_transmission","")),int(entry.get("max_health_points",2000))]
	button.tooltip_text += "\n" + Catalog.capacity_label(entry)
	button.pressed.connect(_choose.bind(entry))
	button.mouse_entered.connect(_preview_vehicle.bind(entry))
	button.focus_entered.connect(_preview_vehicle.bind(entry))
	grid.add_child(button)
	var photo := TextureRect.new()
	photo.name = "Preview"
	photo.position = Vector2(12, 9)
	photo.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	photo.offset_left = 12.0
	photo.offset_right = -12.0
	photo.offset_top = 10.0
	photo.offset_bottom = 143.0
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(photo)
	var health_label := Label.new()
	health_label.text = "HEALTH %d\n%s" % [int(entry.get("max_health_points",2000)),Catalog.capacity_label(entry)]
	health_label.position = Vector2(12, 12)
	health_label.add_theme_font_size_override("font_size", 11)
	health_label.add_theme_color_override("font_color", Color("#e5dbb8"))
	health_label.add_theme_color_override("font_outline_color", Color("#101a1b"))
	health_label.add_theme_constant_override("outline_size", 4)
	health_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(health_label)
	var label := Label.new()
	label.name = "VehicleName"
	label.text = str(entry.display_name)
	label.position = Vector2(12, 151)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_left = 12
	label.offset_right = -12
	label.offset_top = -70
	label.offset_bottom = -38
	label.clip_text = true
	label.add_theme_font_size_override("font_size", 15)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	var note := Label.new()
	note.text = "LV %d/50  /  %s" % [
		inventory.level_for_car(str(entry.id)) if is_instance_valid(inventory) else 1,
		inventory.highest_upgrade_rarity(str(entry.id)).to_upper() if \
			is_instance_valid(inventory) else "UPGRADES LOCKED"]
	note.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	note.offset_left = 12
	note.offset_right = -12
	note.offset_top = -39
	note.offset_bottom = -13
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", RacingStyle.MUTED)
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(note)
	cards.append({"button": button, "preview": photo, "entry": entry,
		"level_note":note})


func _layout_grid() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var wide:=viewport_size.x>=1120.0 and viewport_size.y>=610.0
	var panel: PanelContainer=spotlight.panel
	panel.visible=wide
	var rail_width:=panel.get_combined_minimum_size().x+14.0 if wide else 0.0
	grid.columns = maxi(1, floori((viewport_size.x - 70.0 - 24.0 - rail_width + 12.0) / 222.0))
	launch_button.position = Vector2(minf(410.0, maxf(12.0, viewport_size.x - 350.0)), 24.0)


func _apply_filter(query: String) -> void:
	var needle := query.strip_edges().to_lower()
	var visible_count := 0
	for item in cards:
		var entry: Dictionary = item.entry
		var keep := (needle.is_empty() or needle in str(entry.display_name).to_lower()) and \
			(not is_instance_valid(inventory) or inventory.owns(str(entry.id)))
		(item.button as Button).visible = keep
		if keep:
			visible_count += 1
	title_label.text = "%d OWNED VEHICLES   /   CLICK TO DRIVE" % visible_count if \
		is_instance_valid(inventory) else "%d VEHICLES   /   CLICK TO DRIVE" % visible_count
	scroll.scroll_vertical = 0
	_thumb_clock = 10.0


func _refresh_owned_cars() -> void:
	if not is_instance_valid(overlay) or not overlay.visible:
		return
	_ensure_owned_cards()
	if search != null:
		_apply_filter(search.text)
	if is_instance_valid(inventory):
		for item in cards:
			var entry: Dictionary = item.entry
			(item.level_note as Label).text = "LV %d/50  /  %s" % [
				inventory.level_for_car(str(entry.id)),
				inventory.highest_upgrade_rarity(str(entry.id)).to_upper()]


var remote_garage_allowed:=false
var marker_source: Node
var allow_unrestricted_selection:=true

func _can_open_garage() -> bool:
	# Authored property access takes priority over the nearby legacy building.
	if is_instance_valid(marker_source):
		var marker: Dictionary=marker_source.call("nearby_garage_for",player)
		if not marker.is_empty():return bool(marker_source.call("_enabled",marker)) and not bool(marker_source.call("_is_busy")) and InteractionSpeed.allowed(player.linear_velocity.length())
	# The developer proving ground has no Morrow Coast building.
	return (remote_garage_allowed and not is_instance_valid(marker_source)) or (allow_unrestricted_selection if not is_instance_valid(garage) else garage.can_switch())


func _update_garage_access() -> void:
	if overlay == null or overlay.visible or launch_button == null:
		return
	if is_instance_valid(marker_source):
		var marker: Dictionary=marker_source.call("nearby_garage_for",player)
		if not marker.is_empty():
			launch_button.visible=bool(marker_source.call("_enabled",marker))
			launch_button.disabled=not _can_open_garage()
			launch_button.text="OPEN GARAGE  [ G ]"
			return
	if remote_garage_allowed and not is_instance_valid(marker_source):
		launch_button.visible=true
		launch_button.disabled=false
		launch_button.text="OPEN GARAGE  [ G ]"
		return
	if not is_instance_valid(garage):
		launch_button.visible = allow_unrestricted_selection
		launch_button.disabled = not allow_unrestricted_selection
		launch_button.text = "VEHICLES  [ G ]"
		return
	var prompt_text: String = garage.prompt()
	launch_button.visible = not prompt_text.is_empty()
	launch_button.disabled = not garage.can_switch()
	if not prompt_text.is_empty():
		launch_button.text = prompt_text


func open_hub() -> void:
	if allow_unrestricted_selection or not is_instance_valid(pause_menu):open_menu()
	else:pause_menu.call("open_garage")

func open_menu() -> void:
	if overlay.visible or get_tree().paused or not _can_open_garage():
		return
	if get_node("/root/MenuNavigation").blocks_driving():return
	if online_session.active:
		_prior_external_input=player.external_input
		_online_input_lock=true
		player.external_input=true
		player.command=Vector4.ZERO
		player.nitrous_requested=false
	else:
		_paused_by_selector = true
		get_tree().paused = true
	overlay.visible = true
	launch_button.visible = false
	search.clear()
	_ensure_owned_cards()
	_refresh_owned_cars()
	if is_instance_valid(inventory):_preview_vehicle(Catalog.find_by_id(inventory.active_id))
	elif not cards.is_empty():_preview_vehicle(cards[0].entry)
	search.grab_focus()


func _preview_vehicle(entry: Dictionary) -> void:
	if spotlight.is_empty() or not spotlight.panel.visible or entry.is_empty():return
	var config:=Catalog.make_configuration(entry)
	if is_instance_valid(inventory):inventory.apply_car_upgrades(config,str(entry.id))
	var note: String="CURRENTLY EQUIPPED" if is_instance_valid(inventory) and str(inventory.active_id)==str(entry.id) else "Select the vehicle card to drive."
	RacingStyle.show_vehicle(spotlight,entry,config,note)


func close_menu() -> void:
	if not overlay.visible:
		return
	overlay.visible = false
	launch_button.visible = true
	get_viewport().gui_release_focus()
	_update_garage_access()
	if _paused_by_selector:
		get_tree().paused = false
	_paused_by_selector = false
	if _online_input_lock:
		_online_input_lock=false
		if is_instance_valid(player):player.external_input=_prior_external_input
	if is_instance_valid(pause_menu):pause_menu.call("return_from_garage_submenu")


func _choose(entry: Dictionary) -> void:
	if online_session.active and not player.garage_ghost:return
	if not _can_open_garage():
		return
	if is_instance_valid(inventory) and not inventory.owns(str(entry.id)):
		return
	if not Catalog.select(player, entry):
		return
	if is_instance_valid(inventory) and not inventory.equip(str(entry.id)):
		return
	if is_instance_valid(inventory):
		_apply_build(str(entry.id))
		player.on_upgrade_config_changed(0.0)
	var saved := ConfigFile.new()
	saved.set_value("vehicle", "selected_id", str(entry.id))
	if not is_instance_valid(inventory) or inventory.persist_enabled:
		saved.save("user://streetbound_selected_vehicle.cfg")
	if is_instance_valid(driving_hud) and driving_hud.has_method("on_vehicle_selected"):
		driving_hud.on_vehicle_selected(entry)
	if online_session.active:
		online_session.set_local_car(str(entry.id),inventory)
	close_menu()


func _apply_build(id:String) -> void:
	preload("res://scripts/visual/motor_finish.gd").coat(player,inventory.paint_index(id))
	if is_instance_valid(online_session) and online_session.active:
		const spec=preload("res://scripts/vehicle/upgrade_parts.gd")
		spec.apply_to_config(player.config,spec.spec_parts(spec.lobby_ids(inventory.installed_templates(id))))
	else:inventory.apply_car_upgrades(player.config,id)

func restore_selection() -> void:
	# Restore the catalog model first, then reapply legitimate owned upgrades.
	# The HUD only displays the selected vehicle; it never modifies stats.
	var selected_id := ""
	if is_instance_valid(inventory):
		selected_id = str(inventory.active_id)
	else:
		var file := ConfigFile.new()
		if file.load("user://streetbound_selected_vehicle.cfg") != OK:
			return
		selected_id = str(file.get_value("vehicle", "selected_id", ""))
	var entry := Catalog.find_by_id(selected_id)
	if not entry.is_empty() and Catalog.select(player, entry):
		if is_instance_valid(inventory):
			_apply_build(selected_id)
			player.on_upgrade_config_changed(0.0)
		if is_instance_valid(driving_hud) and driving_hud.has_method("on_vehicle_selected"):
			driving_hud.on_vehicle_selected(entry)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("garage"):
		if overlay.visible:
			close_menu()
		else:
			open_hub()
		get_viewport().set_input_as_handled()
	elif overlay.visible and (event.is_action_pressed("pause") or
			(event is InputEventKey and (event as InputEventKey).pressed and
			((event as InputEventKey).keycode == KEY_ESCAPE or
			(event as InputEventKey).physical_keycode == KEY_ESCAPE))):
		close_menu()
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	if not overlay.visible:
		_access_clock -= dt
		if _access_clock <= 0.0:
			_access_clock = 0.12
			_update_garage_access()
		return
	_thumb_clock += dt
	if _thumb_clock < 0.08:
		return
	_thumb_clock = 0.0
	var viewport_rect := scroll.get_global_rect().grow(250.0)
	var budget := 3
	for item in cards:
		var button: Button = item.button
		var preview: TextureRect = item.preview
		if not button.visible:
			preview.texture = null
			continue
		if not viewport_rect.intersects(button.get_global_rect()):
			preview.texture = null
			continue
		if preview.texture != null or budget <= 0:
			continue
		var path := str((item.entry as Dictionary).texture)
		if not _thumb_cache.has(path):
			var source := load(path) as Texture2D if ResourceLoader.exists(path,"Texture2D") else null
			if source == null:
				continue
			var pixels := source.get_image()
			var rect := Catalog.alpha_bounds(pixels)
			if rect.size.x <= 4 or rect.size.y <= 4:
				continue
			var cropped := pixels.get_region(rect)
			var ratio := minf(200.0 / cropped.get_width(), 137.0 / cropped.get_height())
			cropped.resize(maxi(1, roundi(cropped.get_width() * ratio)),
				maxi(1, roundi(cropped.get_height() * ratio)), Image.INTERPOLATE_LANCZOS)
			_thumb_cache[path] = ImageTexture.create_from_image(cropped)
		preview.texture = _thumb_cache[path]
		budget -= 1
