extends CanvasLayer
const FinderTab=preload("res://scripts/ui/car_finder_tab.gd")
const DriveActionDock=preload("res://scripts/ui/drive_action_dock.gd")
@onready var online_session: Node = get_node_or_null("/root/OnlineSession")
## Drive-in garage selection. In the game world the player must park inside
## Laurel Motor House; proving ground keeps unrestricted testing access.
# Explicit script dependency: class_name lookups are not reliable before Godot imports.
const OwnershipModel = preload("res://scripts/vehicle/vehicle_ownership.gd")
const VehicleThumbnail=preload("res://scripts/ui/vehicle_thumbnail.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const PerformanceStats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const Filters=preload("res://scripts/ui/vehicle_selection_filters.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
const InteractionSpeed=preload("res://scripts/world/interaction_speed.gd")
var player: VehicleController2D
var driving_hud: CanvasLayer
var pause_menu: CanvasLayer
var garage: Node2D
var inventory: OwnershipModel
var _access_clock := 0.0
var overlay: Control
var launch_button: Button
var close_button: Button
var scroll: ScrollContainer
var grid: GridContainer
var search: LineEdit
var vehicle_filters:HBoxContainer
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
var owned_body:VBoxContainer
var owned_help:Label
var finder:VBoxContainer
var finder_slot:VBoxContainer
var owned_tab_button:Button
var find_tab_button:Button
var current_tab:="owned"
var browse_only:=false
var _finder_dirty:=true
var _owned_dirty:=false


func _ready() -> void:
	name = "VehicleSelector"
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	launch_button = Button.new()
	launch_button.name = "OpenVehicleSelector"
	launch_button.text = "GARAGE"+get_node("/root/Controls").shortcut_suffix("garage")
	launch_button.tooltip_text="Open vehicle garage"+get_node("/root/Controls").shortcut_suffix("garage",true)
	RacingStyle.button(launch_button,true,14)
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
	name_label.text = "CARS"
	name_label.add_theme_font_size_override("font_size", 32)
	name_label.add_theme_color_override("font_color",RacingStyle.ACCENT)
	name_label.clip_text=true
	name_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(name_label)
	var close := Button.new()
	close_button=close
	close.name = "CloseVehicleSelector"
	close.text = "RETURN TO DRIVING   [ ESC ]"
	close.custom_minimum_size=Vector2(225,42)
	RacingStyle.button(close,false,15)
	close.pressed.connect(close_menu)
	heading.add_child(close)
	var stripe := ColorRect.new()
	stripe.color=RacingStyle.ACCENT
	stripe.custom_minimum_size.y=3
	stripe.mouse_filter=Control.MOUSE_FILTER_IGNORE
	column.add_child(stripe)
	var tabs:=HBoxContainer.new()
	tabs.name="CarsTabs";tabs.add_theme_constant_override("separation",10)
	column.add_child(tabs)
	owned_tab_button=Button.new();owned_tab_button.name="MyVehiclesTab";owned_tab_button.text="MY VEHICLES"
	find_tab_button=Button.new();find_tab_button.name="FindCarsTabButton";find_tab_button.text="FIND CARS"
	for tab in [owned_tab_button,find_tab_button]:
		tab.custom_minimum_size=Vector2(190,42);tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tabs.add_child(tab)
	owned_tab_button.pressed.connect(func():_switch_tab("owned"))
	find_tab_button.pressed.connect(func():_switch_tab("find"))
	owned_body=VBoxContainer.new();owned_body.name="MyVehiclesBody";owned_body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	owned_body.add_theme_constant_override("separation",9);column.add_child(owned_body)
	finder_slot=VBoxContainer.new();finder_slot.name="FindCarsBody";finder_slot.size_flags_vertical=Control.SIZE_EXPAND_FILL
	column.add_child(finder_slot);finder_slot.hide()
	_style_tabs()
	var help := Label.new()
	owned_help=help
	help.text = "Owned vehicles only. Race to level cars; part rarity unlocks at car LV 10 / 20 / 30 / 40 / 50."
	help.add_theme_font_size_override("font_size", 14)
	help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color",RacingStyle.MUTED)
	owned_body.add_child(help)
	search = LineEdit.new()
	search.name = "VehicleSearch"
	search.placeholder_text = "Search make, model, year or tag…"
	search.tooltip_text="Combine words, e.g. Ford muscle. Road class reflects the fitted car."
	search.custom_minimum_size.y = 39
	RacingStyle.field(search)
	search.text_changed.connect(_apply_filter)
	owned_body.add_child(search)
	vehicle_filters=Filters.new()
	vehicle_filters.configure(search,"garage")
	vehicle_filters.changed.connect(func():_apply_filter(search.text))
	owned_body.add_child(vehicle_filters)
	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 13)
	owned_body.add_child(title_label)
	gallery=HBoxContainer.new()
	gallery.size_flags_vertical=Control.SIZE_EXPAND_FILL
	gallery.add_theme_constant_override("separation",14)
	owned_body.add_child(gallery)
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


func _style_tabs()->void:
	RacingStyle.button(owned_tab_button,current_tab=="owned",17)
	RacingStyle.button(find_tab_button,current_tab=="find",17)
	owned_tab_button.tooltip_text="Owned collection, installed upgrades and current vehicle."
	find_tab_button.tooltip_text="Browse all stock cars and route to their dealerships."

func _switch_tab(which:String)->void:
	if which not in ["owned","find"] or which==current_tab:return
	current_tab=which
	owned_body.visible=which=="owned";finder_slot.visible=which=="find"
	_style_tabs()
	if which=="find":
		if not is_instance_valid(finder):
			finder=FinderTab.new();finder_slot.add_child(finder)
			var dash:Node=pause_menu.get("dashboard") if is_instance_valid(pause_menu) else null
			finder.configure(inventory,dash,_route_to_finder_dealer)
			_finder_dirty=true
		if _finder_dirty:finder.refresh(true);_finder_dirty=false
		find_tab_button.grab_focus()
	else:
		if _owned_dirty:
			var previous_scroll:=scroll.scroll_vertical
			_owned_dirty=false;_refresh_owned_cars()
			scroll.set_deferred("scroll_vertical",previous_scroll)
		owned_tab_button.grab_focus()

func _route_to_finder_dealer(id:String)->void:
	if current_tab!="find" or not is_instance_valid(pause_menu):return
	if pause_menu.call("route_car_from_selector",id):close_menu()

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
	vehicle_filters.set_catalog(available)
	_layout_grid()


func _create_card(entry: Dictionary) -> void:
	var button := Button.new()
	button.name = "Car_" + str(entry.id).replace("-", "_")
	button.custom_minimum_size = Vector2(210, 389)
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
	photo.offset_bottom = 118.0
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
	label.position = Vector2(12, 119)
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_left = 12
	label.offset_right = -12
	label.offset_top = 123
	label.offset_bottom = 150
	label.clip_text = true
	label.add_theme_font_size_override("font_size", 15)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	var tag_row:=Filters.tag_row(entry)
	tag_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	tag_row.offset_left=12
	tag_row.offset_right=-12
	tag_row.offset_top=150
	tag_row.offset_bottom=173
	button.add_child(tag_row)
	var note := Label.new()
	note.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	note.offset_left = 12
	note.offset_right = -12
	note.offset_top = 176
	note.offset_bottom = 202
	note.clip_text=true
	note.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", RacingStyle.MUTED)
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(note)
	var ratings=StatPanel.new()
	ratings.configure(true,true)
	ratings.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	ratings.offset_left=12
	ratings.offset_right=-12
	ratings.offset_top=207
	ratings.offset_bottom=376
	button.add_child(ratings)
	var item:Dictionary={"button":button,"preview":photo,"entry":entry,
		"level_note":note,"performance":ratings}
	_refresh_card_build(item)
	cards.append(item)


func _layout_grid() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var pixels:=Vector2(get_window().size)
	var wide:=viewport_size.x>=1120.0 and viewport_size.y>=610.0 and pixels.x>=1120.0 and pixels.y>=610.0
	var panel: PanelContainer=spotlight.panel
	var was_wide:=panel.visible
	panel.visible=wide
	var rail_width:=panel.get_combined_minimum_size().x+14.0 if wide else 0.0
	var target_width:=210.0/maxf(.66,minf(1.0,pixels.x/maxf(1.0,viewport_size.x)))
	var available:=maxf(1.0,viewport_size.x-70.0-24.0-rail_width)
	grid.columns=maxi(1,floori((available+12.0)/(target_width+12.0)))
	var scale_factor:=clampf(viewport_size.x/maxf(1.0,pixels.x),1.0,1.30)
	for item in cards:
		var button:Button=item.button
		button.custom_minimum_size=Vector2(minf(target_width,available),389.0+(scale_factor-1.0)*100.0)
		item.performance.offset_bottom=button.custom_minimum_size.y-12.0
		item.performance.set_readable_scale(scale_factor)
	DriveActionDock.place(launch_button,viewport_size,DriveActionDock.GARAGE)
	if wide and not was_wide and overlay.visible and current_tab=="owned":_apply_filter(search.text)


func _apply_filter(query: String) -> void:
	var chosen:Dictionary=vehicle_filters.values() if is_instance_valid(vehicle_filters) else {}
	var visible_count:=0
	var first:Dictionary={}
	var preview_visible:=false
	for item in cards:
		var entry:Dictionary=item.entry
		var owned:bool=not is_instance_valid(inventory) or inventory.owns(str(entry.id))
		var keep:=owned and SelectionMeta.matches(entry,str(item.road_class),query,chosen,owned,false)
		(item.button as Button).visible=keep
		if keep:
			visible_count+=1
			if first.is_empty():first=entry
			if str(spotlight.get("id",""))==str(entry.id):preview_visible=true
	var action:="VIEW ONLY · EQUIP AT A GARAGE" if browse_only else "CLICK TO DRIVE"
	title_label.text=("%d / %d OWNED VEHICLES   /   %s"%[visible_count,cards.size(),action] if is_instance_valid(inventory) else "%d / %d VEHICLES   /   %s"%[visible_count,cards.size(),action]) if visible_count>0 else "NO MATCHING VEHICLES   /   CLEAR FILTERS TO SEE YOUR COLLECTION"
	scroll.scroll_vertical=0
	if not spotlight.is_empty() and spotlight.panel.visible and not preview_visible:
		if first.is_empty():RacingStyle.show_vehicle(spotlight,{},null,"No matches. Clear filters.")
		else:_preview_vehicle(first)
	_thumb_clock=10.0

## Reuse stats only when the full resolved installed build and current
## level/rarity are unchanged; never cache a fitted configuration by ID
## alone. A new rolled item or mutable modifier invalidates the receipt.
func _refresh_card_build(item:Dictionary)->void:
	var entry:Dictionary=item.entry
	var id:=str(entry.id)
	var fitted:=is_instance_valid(inventory)
	# Explicitly typed empty array: 4.4.1 does not preserve the
	# Array[Dictionary] type of the empty arm of a ternary.
	var templates:Array[Dictionary]=[]
	if fitted:templates=inventory.installed_templates(id)
	var level:=inventory.level_for_car(id) if fitted else 1
	var rarity:=inventory.highest_upgrade_rarity(id).to_upper() if fitted else "STOCK"
	var signature:Array=[fitted,level,rarity,templates]
	if item.get("build_signature",[])==signature:return
	item.build_signature=signature.duplicate(true)
	var cfg:=Catalog.make_configuration(entry)
	if fitted:UpgradeParts.apply_to_config(cfg,templates)
	item.road_class=str(UpgradeParts.rating(cfg)["class"])
	(item.level_note as Label).text="LV %d/50  ·  CLASS %s  ·  %s"%[level,item.road_class,rarity]
	var data:=PerformanceStats.stock(entry) if templates.is_empty() else PerformanceStats.measure(cfg)
	item.performance.show_stats(data,"FITTED" if fitted else "STOCK")
	item.button.tooltip_text=str(entry.display_name)+"\n"+" · ".join(SelectionMeta.tags(entry))+"\n"+PerformanceStats.numbers(data)+"\n"+str(entry.drivetrain)+" · "+Catalog.reference_label(entry)+"\n"+Catalog.capacity_label(entry)+"\n"+PerformanceStats.EXPLAIN


func _refresh_owned_cars() -> void:
	_finder_dirty=true
	if not is_instance_valid(overlay) or not overlay.visible:return
	if current_tab=="find":
		_owned_dirty=true
		if is_instance_valid(finder):finder.refresh(true);_finder_dirty=false
		return
	_ensure_owned_cards()
	for item in cards:_refresh_card_build(item)
	if search!=null:_apply_filter(search.text)
	if not str(spotlight.get("id","")).is_empty():
		for item in cards:
			if item.button.visible and str(item.entry.id)==str(spotlight.id):_preview_vehicle(item.entry);break

var remote_garage_allowed:=false
var marker_source: Node
var allow_unrestricted_selection:=true

func _can_open_garage() -> bool:
	# Authored property access takes priority over the nearby legacy building.
	if is_instance_valid(marker_source):
		var marker: Dictionary=marker_source.call("nearby_garage_for",player)
		if not marker.is_empty():return bool(marker_source.call("_enabled",marker)) and not bool(marker_source.call("_is_busy")) and InteractionSpeed.allowed(player.linear_velocity.length())
	# The developer proving ground has no garage building.
	return (remote_garage_allowed and not is_instance_valid(marker_source)) or (allow_unrestricted_selection if not is_instance_valid(garage) else garage.can_switch())


func _update_garage_access() -> void:
	if overlay == null or overlay.visible or launch_button == null:
		return
	var suffix:String=get_node("/root/Controls").shortcut_suffix("garage")
	var tooltip_suffix:String=get_node("/root/Controls").shortcut_suffix("garage",true)
	if is_instance_valid(marker_source):
		var marker: Dictionary=marker_source.call("nearby_garage_for",player)
		if not marker.is_empty():
			launch_button.visible=bool(marker_source.call("_enabled",marker))
			launch_button.disabled=not _can_open_garage()
			launch_button.text="OPEN GARAGE"+suffix
			launch_button.tooltip_text="Open Garage"+tooltip_suffix
			return
	if remote_garage_allowed and not is_instance_valid(marker_source):
		launch_button.visible=true
		launch_button.disabled=false
		launch_button.text="OPEN GARAGE"+suffix
		launch_button.tooltip_text="Open Garage"+tooltip_suffix
		return
	if not is_instance_valid(garage):
		launch_button.visible = allow_unrestricted_selection
		launch_button.disabled = not allow_unrestricted_selection
		launch_button.text = "CARS"+suffix
		launch_button.tooltip_text="Open Cars"+tooltip_suffix
		return
	var prompt_text: String = garage.prompt()
	launch_button.visible = not prompt_text.is_empty()
	launch_button.disabled = not garage.can_switch()
	if not prompt_text.is_empty():
		# Keep the same actionable/disabled state and full guidance in the
		# tooltip, but show concise contextual copy within the compact dock.
		launch_button.tooltip_text=prompt_text
		if prompt_text.begins_with("OPEN GARAGE"):
			launch_button.text="OPEN GARAGE"+suffix
			launch_button.tooltip_text="Open Garage"+tooltip_suffix
		elif prompt_text.begins_with("SLOW TO"):launch_button.text="SLOW TO 15 MPH"
		elif prompt_text.begins_with("DRIVE INTO"):launch_button.text="GARAGE / "+prompt_text.get_slice("/",1).strip_edges()
		else:launch_button.text=prompt_text


func open_hub() -> void:
	if allow_unrestricted_selection or not is_instance_valid(pause_menu):open_menu()
	else:pause_menu.call("open_garage")

func open_menu(from_garage: bool=false,view_only:bool=false,from_pause:bool=false) -> void:
	if overlay.visible or get_tree().paused or (not view_only and not _can_open_garage()):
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
	close_button.text="RETURN TO GARAGE   [ ESC ]" if from_garage else ("RETURN TO PAUSE   [ ESC ]" if from_pause else "RETURN TO DRIVING   [ ESC ]")
	browse_only=view_only
	current_tab="owned";owned_body.show();finder_slot.hide();_style_tabs()
	owned_help.text="Browse your owned vehicles. Visit an accessible garage to equip a car or manage its build." if browse_only else "Owned vehicles only. Race to level cars; part rarity unlocks at car LV 10 / 20 / 30 / 40 / 50."
	_finder_dirty=true;_owned_dirty=false
	# Cars is a full-screen modal; keep transient driving loot notices below it.
	layer = 19
	overlay.visible = true
	launch_button.visible = false
	_ensure_owned_cards()
	vehicle_filters.reset()
	_refresh_owned_cars()
	if is_instance_valid(inventory):_preview_vehicle(Catalog.find_by_id(inventory.active_id))
	elif not cards.is_empty():_preview_vehicle(cards[0].entry)
	search.grab_focus()


func _preview_vehicle(entry: Dictionary) -> void:
	if spotlight.is_empty() or not spotlight.panel.visible or entry.is_empty():return
	var config:=Catalog.make_configuration(entry)
	var factory:=UpgradeParts.rating(config)
	if is_instance_valid(inventory):inventory.apply_car_upgrades(config,str(entry.id))
	var tuned:=UpgradeParts.rating(config)
	var note: String="CURRENTLY EQUIPPED" if is_instance_valid(inventory) and str(inventory.active_id)==str(entry.id) else ("Equip at an accessible garage." if browse_only else "Select the vehicle card to drive.")
	note+="  ·  Stock %s  →  Road %s %d"%[factory["class"],tuned["class"],tuned.score]
	RacingStyle.show_vehicle(spotlight,entry,config,note)


func close_menu() -> void:
	if not overlay.visible:
		return
	overlay.visible = false
	layer = 16
	launch_button.visible = true
	get_viewport().gui_release_focus()
	_update_garage_access()
	if _paused_by_selector:
		get_tree().paused = false
	_paused_by_selector = false
	if _online_input_lock:
		_online_input_lock=false
		if is_instance_valid(player):player.external_input=_prior_external_input
	if is_instance_valid(pause_menu):pause_menu.call("return_from_cars")
	browse_only=false


func _choose(entry: Dictionary) -> void:
	if browse_only:
		title_label.text="VISIT AN ACCESSIBLE GARAGE TO EQUIP THIS VEHICLE"
		return
	if online_session.active and not player.garage_ghost:return
	if not _can_open_garage():
		return
	if is_instance_valid(inventory) and not inventory.owns(str(entry.id)):
		return
	var attempted_save:=[false]
	var persist:=Callable()
	if is_instance_valid(inventory):
		persist=func()->bool:
			attempted_save[0]=true
			return inventory.equip(str(entry.id))
	if not Catalog.select(player, entry, persist):
		title_label.text="COULD NOT SAVE SELECTION / CURRENT VEHICLE UNCHANGED" if attempted_save[0] else "VEHICLE UNAVAILABLE / CURRENT VEHICLE UNCHANGED"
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
	inventory.apply_car_upgrades(player.config,id)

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


func _input(event: InputEvent) -> void:
	# Search editors may consume Escape before _unhandled_input. Treat it
	# as the visible Return action without stealing Escape from a popup.
	if not is_instance_valid(overlay) or not overlay.visible or not event is InputEventKey:return
	var key:=event as InputEventKey
	if not key.pressed or key.echo or (key.keycode!=KEY_ESCAPE and key.physical_keycode!=KEY_ESCAPE):return
	var scope:Dictionary=get_node("/root/MenuNavigation").active_scope()
	if scope.is_empty() or scope.root.get_ref()!=overlay:return
	var focused:=get_viewport().gui_get_focus_owner()
	if focused is OptionButton and focused.get_popup().visible:return
	get_viewport().set_input_as_handled()
	close_menu()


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
	if current_tab!="owned":return
	_thumb_clock += dt
	if _thumb_clock < 0.08:
		return
	_thumb_clock = 0.0
	var viewport_rect := scroll.get_global_rect().grow(250.0)
	var created:=false
	var pending:=false
	for item in cards:
		var button: Button = item.button
		var preview: TextureRect = item.preview
		if not button.visible:
			preview.texture = null
			continue
		if not viewport_rect.intersects(button.get_global_rect()):
			preview.texture = null
			continue
		if preview.texture != null:
			continue
		var path := str((item.entry as Dictionary).texture)
		if not _thumb_cache.has(path):
			if created:
				pending=true
				continue
			var thumbnail:=VehicleThumbnail.texture(path,Vector2(200,137))
			if thumbnail==null:continue
			created=true
			_thumb_cache[path]=thumbnail
		preview.texture = _thumb_cache[path]
	# Continue on the next rendered frame while new visible art is pending.
	# Cached textures can be reassigned immediately without a readback.
	if pending:_thumb_clock=1.0
