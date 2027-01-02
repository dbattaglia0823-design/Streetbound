extends Control
## Native, pause-safe Streetbound hub. Display values are drawn from the live
## vehicle, saved progression, map and actual race nodes; no invented payouts.
const VehicleThumbnail=preload("res://scripts/ui/vehicle_thumbnail.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Progression = preload("res://scripts/vehicle/race_progression.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const CrewPortraits = preload("res://scripts/ui/crew_portraits.gd")
const CrewEffects = preload("res://scripts/ui/crew_effects_view.gd")
const CrimeCareer = preload("res://scripts/world/driving_contract_rules.gd")
const RouteGraphic = preload("res://scripts/ui/race_route_preview.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const DESIGN := Vector2(1440, 800)
const CAR_BATCH_SIZE := 18
const WHITE := RacingStyle.TEXT
const MUTED := RacingStyle.MUTED
const LIME := RacingStyle.ACCENT
const TEAL := RacingStyle.NITROUS
const DARK := RacingStyle.INK
var menu
var vehicle: Node2D
var economy
var map_hud: Node
var upgrades: CanvasLayer
var section := "events"
var garage_mode:=false
var _career_second := -1
var event_filter := "all"
var _preview_courses_ready:=false
var nav_buttons: Dictionary = {}
var filter_buttons: Dictionary = {}
var content: Control
var header_level: Label
var header_money: Label
var header_xp: ProgressBar
var driver_level: Label
var driver_xp_text: Label
var driver_xp: ProgressBar
var driver_balance: Label
var driver_district: Label
var car_image: TextureRect
var car_name: Label
var car_level: Label
var car_power: Label
var car_drive: Label
const PerformanceStats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const DealerConfig=preload("res://scripts/world/dealership_config.gd")
const Filters=preload("res://scripts/ui/vehicle_selection_filters.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
var current_performance
var car_grip: Label
var car_weight: Label
# The 244px driving minimap is too small to enlarge without blur.
var detail_render: SubViewport
var detail_view: Control
var map_image: TextureRect
var map_status: Label
var map_full_preview: TextureRect
var events_list: VBoxContainer
var event_rows: Array[Button] = []
# Rebuilt from the canonical vehicle catalog whenever Cars is opened.
var car_rows: Array[Dictionary] = []
var car_filtered: Array[Dictionary] = []
var car_row_parent: VBoxContainer
var car_load_more: Button
var car_search: LineEdit
var car_filters:HBoxContainer
var car_empty_label:Label
var car_scroller: ScrollContainer
var car_count_label: Label
# Small, lazily created previews avoid loading all vehicle art on pause.
var car_thumbnail_cache: Dictionary = {}
var _sorted_car_entries:Array[Dictionary]=[]
var _car_sort_sources:Array[Dictionary]=[]
var _car_sort_keys:Array=[]
var _car_thumbs_dirty:=true
var _last_thumb_rect:=Rect2()
var _last_thumb_scroll:=-1

func _ready() -> void:
	name = "StreetboundPauseHub"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = DESIGN
	_build_frame()
	# The high-resolution preview has no reason to render at initial startup.
	show_section("events")

func _skin(fill: Color, edge: Color, curve: int = 13) -> StyleBoxFlat:
	return RacingStyle.surface(fill,edge,mini(curve,3))

func _panel(parent: Control, node_name: String, rect: Rect2,
		fill: Color = Color("#1b2027"), edge: Color = Color("#48515c")) -> Panel:
	var p := Panel.new()
	p.name = node_name
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := _skin(fill, edge)
	style.shadow_color = Color(0.0, 0.0, 0.0, .25)
	style.shadow_size = 2
	p.add_theme_stylebox_override("panel", style)
	parent.add_child(p)
	return p

func _label(parent: Control, node_name: String, words: String, rect: Rect2,
		font_px: int = 15, tint: Color = WHITE, wrap_text: bool = false) -> Label:
	var l := Label.new()
	l.name = node_name
	l.text = words
	# Godot 4.4's fallback font reports roughly 3 pixels of line height
	# per requested font pixel in this project. Size to the available row
	# BEFORE parenting; later minimum-size changes cannot undo an expansion.
	var effective_px: int = font_px
	if int(Engine.get_version_info().get("minor", 6)) <= 4:
		effective_px = mini(font_px, maxi(5, floori((rect.size.y - 1.0) / 3.0)))
	l.add_theme_font_size_override("font_size", effective_px)
	l.position = rect.position
	l.add_theme_color_override("font_color", tint)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Never let multiline text paint behind the neighboring card.
	l.clip_text = true
	if wrap_text:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	# The fallback font in Godot 4.4 can report 3x the line height of 4.6.
	# A label must fit its allotted row rather than letting its theme
	# minimum paint across the next row or outside its panel.
	var minimum_height: float = l.get_combined_minimum_size().y
	if minimum_height > rect.size.y and rect.size.y > 0.0:
		var fitted_size: int = maxi(5, floori(effective_px * rect.size.y / minimum_height))
		l.add_theme_font_size_override("font_size", mini(effective_px, fitted_size))
	l.size = rect.size
	return l

func _button(parent: Control, node_name: String, title: String, rect: Rect2,
		action: Callable, emphasis: bool = false) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = title
	b.position = rect.position
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.clip_text = true
	RacingStyle.button(b,emphasis,16)
	b.pressed.connect(action)
	parent.add_child(b)
	b.size = rect.size
	return b

func _build_frame() -> void:
	# Header, left category rail, central page, and three right-side cards.
	var header := _panel(self, "PauseHeader", Rect2(28, 18, 1382, 61),
		RacingStyle.INK, RacingStyle.EDGE)
	_label(header, "Brand", "STREETBOUND   /   PAUSED",
		Rect2(21, 4, 535, 53), 27, WHITE)
	var accent:=ColorRect.new()
	accent.position=Vector2(0,0);accent.size=Vector2(5,61);accent.color=LIME
	accent.mouse_filter=Control.MOUSE_FILTER_IGNORE
	header.add_child(accent)
	var quick := _panel(header, "ProgressHeader", Rect2(934, 6, 426, 48),
		Color("#20262e"), Color("#525d68"))
	header_level = _label(quick, "HeaderLevel", "DRIVER LV 1",
		Rect2(17, 4, 131, 20), 13)
	header_xp = _progress(quick, Rect2(152, 17, 119, 9))
	header_money = _label(quick, "HeaderMoney", "$ 0",
		Rect2(290, 5, 124, 36), 18, RacingStyle.POSITIVE)
	var rail := _panel(self, "Navigation", Rect2(28, 97, 210, 650),
		RacingStyle.INK, RacingStyle.EDGE)
	_label(rail, "BrowseCaption", "EXPLORE", Rect2(18, 16, 177, 23), 12, LIME)
	var definitions := [
		["resume", "RESUME"], ["map", "WORLD MAP"],
		["events", "EVENTS"], ["career", "CAREER"], ["cars", "CARS"],
		["upgrades", "UPGRADES"], ["settings", "SETTINGS"],
		["main_menu", "MAIN MENU"], ["quit", "EXIT GAME"]
	]
	for i in definitions.size():
		var key: String = str(definitions[i][0])
		var button: Button = _button(rail, "Nav_" + key, str(definitions[i][1]),
			Rect2(13, 47 + i * 58, 184, 49), _navigate.bind(key))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_constant_override("h_separation", 11)
		button.add_theme_font_size_override("font_size", 21)
		nav_buttons[key] = button
	for key in ["garage","crew"]:
		nav_buttons[key]=_button(rail,"Nav_"+key,{"garage":"GARAGE","crew":"CREW"}[key],Rect2(13,47,184,49),_navigate.bind(key))
		nav_buttons[key].hide()
	var more := _button(rail, "NavMore", "•••  More", Rect2(13, 576, 184, 50),
		_navigate.bind("more"))
	more.alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav_buttons["more"] = more
	_panel(self, "ContentPanel", Rect2(250, 97, 781, 650),
		RacingStyle.INK, RacingStyle.EDGE)
	content = Control.new()
	content.name = "PageContent"
	content.position = Vector2(250, 97)
	content.size = Vector2(781, 650)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(content)
	var driver := _panel(self, "DriverCard", Rect2(1043, 97, 367, 160),
		RacingStyle.PANEL, Color("#48515c"))
	_label(driver, "DriverEyebrow", "DRIVER", Rect2(18, 7, 120, 24), 14, LIME)
	driver_level = _label(driver, "DriverLevel", "DRIVER LV 1",
		Rect2(18, 36, 162, 25), 17)
	driver_xp_text = _label(driver, "DriverXPText", "",
		Rect2(181, 37, 169, 22), 12, MUTED)
	driver_xp_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	driver_xp = _progress(driver, Rect2(18, 66, 332, 10))
	# ProgressBar has a minimum height greater than 10px; keep money below it.
	_label(driver, "CashCaption", "CASH", Rect2(18, 100, 125, 20), 12, MUTED)
	driver_balance = _label(driver, "DriverCash", "$0",
		Rect2(164, 100, 186, 23), 17, LIME)
	driver_balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	driver_district = _label(driver, "DriverDistrict", _map_name().to_upper(),
		Rect2(18, 131, 332, 21), 13, WHITE)
	var car := _panel(self, "CurrentCarCard", Rect2(1043, 267, 367, 248),
		RacingStyle.PANEL, Color("#48515c"))
	_label(car, "CurrentCarCaption", "CURRENT CAR", Rect2(18, 8, 194, 25), 14, LIME)
	var photo_background := ColorRect.new()
	photo_background.position = Vector2(18, 35)
	photo_background.size = Vector2(155, 72)
	photo_background.color = Color("#242a31")
	car.add_child(photo_background)
	car_image = TextureRect.new()
	car_image.material=preload("res://scripts/visual/motor_finish.gd").enamel(true)
	car_image.name = "EquippedCarImage"
	car_image.position = Vector2(22, 38)
	car_image.size = Vector2(147, 66)
	car_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	car_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	car_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	car.add_child(car_image)
	car_name = _label(car, "CarName", "CURRENT VEHICLE",
		Rect2(190, 35, 159, 47), 20, WHITE, true)
	car_level = _label(car, "CarLevel", "CAR LV 1",
		Rect2(190, 82, 160, 25), 14, LIME)
	car_power = _label(car, "Horsepower", "—", Rect2(18, 108, 104, 20), 14)
	car_drive = _label(car, "Drivetrain", "—", Rect2(124, 108, 70, 20), 14)
	car_grip = _label(car, "TireGrip", "—", Rect2(196, 108, 152, 20), 14)
	car_grip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	car_weight = _label(car, "Mass", "", Rect2(19, 129, 331, 18), 11, MUTED)
	current_performance=StatPanel.new()
	current_performance.configure(true,false)
	car.add_child(current_performance)
	current_performance.position=Vector2(18,150)
	current_performance.size=Vector2(331,93)
	var area := _panel(self, "AreaMapCard", Rect2(1043, 525, 367, 222),
		RacingStyle.PANEL, Color("#48515c"))
	_label(area, "MapCaption", "AREA MAP — "+_map_name().to_upper(),
		Rect2(16, 6, 244, 24), 13, LIME)
	var map_action := _button(area, "OpenMap", "OPEN MAP",
		Rect2(262, 6, 91, 27), _navigate.bind("map"))
	map_action.add_theme_font_size_override("font_size", 11)
	var map_bg := ColorRect.new()
	map_bg.position = Vector2(15, 39)
	map_bg.size = Vector2(337, 153)
	map_bg.color = Color("#242b33")
	area.add_child(map_bg)
	map_image = TextureRect.new()
	map_image.name = "LiveLocalMap"
	map_image.position = Vector2(15, 39)
	map_image.size = Vector2(337, 153)
	# Crop for this wide slot; do not distort the map's native aspect ratio.
	map_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	map_image.clip_contents = true
	map_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	area.add_child(map_image)
	map_status = _label(area, "MapSource", "Live local streets", Rect2(19, 197, 331, 18),
		11, MUTED)
	_panel(self, "FooterBacking", Rect2(28, 753, 1382, 38),
		Color("#14181e", 0.93), Color("#424a54"))
	_label(self, "FooterInstructions",
		"ESC  Back / Resume     •     ENTER  Select     •     Drive to an event to start",
		Rect2(42, 755, 940, 32), 13, MUTED)
	_label(self, "FooterBrand", "STREETBOUND  •  "+_map_name().to_upper(),
		Rect2(1096, 755, 292, 32), 12, LIME)

func _build_detail_map() -> void:
	if is_instance_valid(detail_render):
		return
	if not is_instance_valid(map_hud) or not map_hud.has_method("map_view"):
		return
	# Compose the same live streets/road geometry into one crisp source.
	# 960x880 is about double the main map's display resolution.
	detail_render = SubViewport.new()
	detail_render.name = "PauseMapHighResolution"
	detail_render.size = Vector2i(960, 880)
	detail_render.disable_3d = true
	detail_render.transparent_bg = false
	detail_render.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(detail_render)
	# The pause preview follows the vehicle like the compact driving map, but
	# it is a separate high-resolution native render, not the lightweight tiles.
	detail_view = map_hud.call("map_view", detail_render, Vector2(960, 880), true, true) as Control
	if is_instance_valid(detail_view):
		# Map chunk streaming must continue while the game is paused.
		# Stream map chunks only while the pause hub is visible.
		detail_view.process_mode = Node.PROCESS_MODE_DISABLED
		detail_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Labels, navigation markers and the car cursor must stay readable
		# after the 2x map is downsampled into its on-screen cards.
		detail_view.set_meta("pause_render_density", 2.0)
		detail_view.ink.label_scale = 2.0
		detail_view.cursor.scale = Vector2(2.0, 2.0)
		detail_view.scale_bar.visible = false
	map_image.texture = detail_render.get_texture()


func set_render_active(active: bool) -> void:
	if active and not is_instance_valid(detail_render):
		_build_detail_map()
	if is_instance_valid(detail_render):
		detail_render.render_target_update_mode = (
			SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED)
	if is_instance_valid(detail_view):
		detail_view.process_mode = (
			Node.PROCESS_MODE_ALWAYS if active else Node.PROCESS_MODE_DISABLED)


func _progress(parent: Control, bounds: Rect2) -> ProgressBar:
	var b := ProgressBar.new()
	b.position = bounds.position
	# Hide the default percentage BEFORE sizing: otherwise Godot 4.4
	# holds its original 52px label-minimum height even for a slim bar.
	b.show_percentage = false
	# The progress label is hidden. A tiny font prevents Godot 4.4 from
	# reserving an invisible 52px text row inside this 10px meter.
	b.add_theme_font_size_override("font_size", 1)
	b.min_value = 0
	b.max_value = 1
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("background", _skin(Color("#414953"), Color.TRANSPARENT, 3))
	b.add_theme_stylebox_override("fill", _skin(LIME, Color.TRANSPARENT, 3))
	parent.add_child(b)
	b.size = bounds.size
	return b

func _style_navigation() -> void:
	for key in nav_buttons:
		var button: Button = nav_buttons[key]
		var selected: bool = key == section
		RacingStyle.button(button,selected or key=="resume",17 if key!="more" else 15)
		if key=="quit" or (key=="resume" and garage_mode):
			var normal := RacingStyle.surface(Color("#b51e30"),Color("#ff293e"),3)
			normal.set_content_margin_all(6)
			var hover := normal.duplicate() as StyleBoxFlat
			hover.bg_color=Color("#d5293c")
			var pressed := normal.duplicate() as StyleBoxFlat
			pressed.bg_color=Color("#831424")
			var focus := RacingStyle.surface(Color.TRANSPARENT,Color("#ffb0b8"),3)
			focus.draw_center=false
			focus.set_border_width_all(2)
			button.add_theme_stylebox_override("normal",normal)
			button.add_theme_stylebox_override("hover",hover)
			button.add_theme_stylebox_override("pressed",pressed)
			button.add_theme_stylebox_override("focus",focus)
			for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
				button.add_theme_color_override(state,Color.WHITE)

func _navigate(destination: String) -> void:
	match destination:
		"resume":
			menu.resume_game()
		"cars","collection":
			menu.open_cars()
		"garage":
			if garage_mode:show_section("garage")
			else:menu.route_to_garage()
		"settings":
			menu.open_settings()
		"main_menu":
			menu._handle_action("nav.main_menu", {})
		"quit":
			menu._handle_action("game.quit", {})
		_:
			show_section(destination)

func show_section(which: String) -> void:
	section = which if which in ["map", "events", "career", "crew", "cars", "upgrades", "more","garage"] else "events"
	_style_navigation()
	car_rows.clear()
	car_filtered.clear()
	car_search = null
	car_filters = null
	car_empty_label=null
	car_scroller = null
	car_count_label = null
	car_row_parent = null
	car_load_more = null
	set_process(section in ["cars","career"])
	_career_second = -1
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	match section:
		"garage":
			_show_garage()
		"events":
			_show_events()
		"career":
			_show_career()
		"crew":
			_show_crew()
		"map":
			_show_map()
		"cars":
			_show_cars()
		"upgrades":
			_show_upgrades()
		"more":
			_show_more()

func set_garage_mode(enabled: bool) -> void:
	garage_mode=enabled
	var keys: Array=["garage","cars","upgrades","crew","career","resume"] if enabled else ["resume","map","events","career","cars","garage","settings","main_menu","quit","more"]
	for key in nav_buttons:
		var button: Button=nav_buttons[key]
		button.visible=keys.has(key)
		if button.visible:
			button.position.y=47+keys.find(key)*58
			# Keep Tab order consistent with the visible vertical order.
			var i:int=keys.find(key)
			button.focus_neighbor_top=button.get_path_to(nav_buttons[keys[i-1]]) if i>0 else NodePath("")
			button.focus_neighbor_bottom=button.get_path_to(nav_buttons[keys[i+1]]) if i+1<keys.size() else NodePath("")
	for i in keys.size():
		var button:Button=nav_buttons[keys[i]]
		button.get_parent().move_child(button,i+1)
	nav_buttons.resume.text="LEAVE GARAGE" if enabled else "RESUME"
	nav_buttons.garage.text="WORKSHOP" if enabled else "FIND GARAGE"
	get_node("PauseHeader/Brand").text="STREETBOUND   /   GARAGE" if enabled else "STREETBOUND   /   PAUSED"
	get_node("Navigation/BrowseCaption").text="MOTOR HOUSE" if enabled else "EXPLORE"
	get_node("FooterInstructions").text="ESC  Leave garage   •   ENTER  Select   •   Manage your vehicles and crew" if enabled else "ESC  Back / Resume     •     ENTER  Select     •     Drive to an event to start"
	get_node("AreaMapCard").visible=not enabled

func _current_garage() -> Dictionary:
	var markers: Node=menu.get_parent().get_node_or_null("AuthoredMapMarkers")
	if not is_instance_valid(markers):return {}
	return markers.call("nearby_garage_for",vehicle)

func _garage_world_id() -> String:
	var markers: Node=menu.get_parent().get_node_or_null("AuthoredMapMarkers")
	return str(markers.get("world_id")) if is_instance_valid(markers) else ""

func _set_garage_spawn() -> void:
	if not garage_mode or not menu.garage_access_allowed():return
	var marker:=_current_garage()
	if not marker.is_empty() and economy.set_preferred_garage(_garage_world_id(),marker):show_section("garage")

const BodyFinish=preload("res://scripts/visual/motor_finish.gd")
const WorkshopWallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const WorkshopParts=preload("res://scripts/vehicle/upgrade_parts.gd")

func _workshop_controls(bay:Control,preview:TextureRect,marker:Dictionary) -> void:
	var current:=int(economy.paint_index(economy.active_id))
	var colors:=OptionButton.new()
	colors.name="PaintFinish"
	colors.position=Vector2(24,181)
	colors.size=Vector2(175,38)
	colors.fit_to_longest_item=false
	for i in WorkshopWallet.PAINTS.size():
		var required:=int(WorkshopWallet.PAINT_LEVELS[i])
		colors.add_item(str(WorkshopWallet.PAINTS[i])+("  LV %d"%required if required>economy.player_level() else ""))
		colors.set_item_disabled(i,required>economy.player_level())
	colors.select(current)
	bay.add_child(colors)
	var apply_paint:=_button(bay,"BuyPaint","EQUIPPED",Rect2(24,228,175,42),func():
		if not garage_mode or not menu.garage_access_allowed():return
		var result:String=economy.respray(colors.selected)
		if result=="painted":
			BodyFinish.coat(vehicle,colors.selected)
			_refresh_car()
			var session:=get_node_or_null("/root/OnlineSession")
			if is_instance_valid(session) and session.active:session.set_local_car(economy.active_id,economy)
			_refresh_profile()
			show_section("garage")
		else:colors.tooltip_text=result.replace("_"," "))
	apply_paint.disabled=true
	colors.item_selected.connect(func(i:int):
		preview.material=BodyFinish.finish(i,true)
		apply_paint.disabled=i==current or (i!=0 and economy.balance<WorkshopWallet.PAINT_COST)
		apply_paint.text="EQUIPPED" if i==current else "RESTORE" if i==0 else "RESPRAY   $%d"%WorkshopWallet.PAINT_COST)
	var stage:=int(economy.bay_level(_garage_world_id(),marker))
	var next:=stage+1
	var note:="CREW DISCOUNT\n+5% PER STAGE"
	var text:="MAX STAGE"
	var available:=false
	if marker.is_empty():
		text="STOCK BAY"
		note="UPGRADE AT A\nMAP GARAGE"
	elif next<Progression.BAY_LEVELS.size():
		var fee:=int(Progression.BAY_UPGRADES[next])
		var level:=int(Progression.BAY_LEVELS[next])
		available=economy.balance>=fee and economy.player_level()>=level
		text="BAY %d   $%s"%[next+1,_money(fee)] if economy.player_level()>=level else "LEVEL %d"%level
	_label(bay,"BayService",note,Rect2(541,171,174,52),13,WHITE)
	var button:=_button(bay,"UpgradeBay",text,Rect2(534,228,175,42),func():
		if not garage_mode or not menu.garage_access_allowed() or _current_garage()!=marker:return
		if economy.improve_bay(_garage_world_id(),marker)=="upgraded":
			_refresh_profile()
			show_section("garage"))
	button.disabled=not available

func _show_garage() -> void:
	var marker:=_current_garage()
	var tier:=str(marker.get("properties",{}).get("garage_tier","starter")).capitalize()
	var discount: int=economy.garage_crew_discount(_garage_world_id(),marker)
	_heading(tier.to_upper()+" GARAGE",str(marker.get("name","YOUR GARAGE")).to_upper(),"Your vehicle, parts and crew in one place. Crew hiring discount: %d%%."%discount)
	var bay:=_panel(content,"WorkshopBay",Rect2(25,136,731,338),Color("#22282d"),Color("#68727a"))
	var floor_rect:=ColorRect.new()
	floor_rect.color=Color("#343b40")
	floor_rect.position=Vector2(12,42)
	floor_rect.size=Vector2(707,284)
	floor_rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bay.add_child(floor_rect)
	var deck:=ShaderMaterial.new()
	deck.shader=preload("res://scripts/visual/service_bay.gdshader")
	floor_rect.material=deck
	for side in [0,1]:
		var stripe:=ColorRect.new()
		stripe.color=Color("#d6aa51");stripe.position=Vector2(218+side*294,58);stripe.size=Vector2(4,252)
		stripe.mouse_filter=Control.MOUSE_FILTER_IGNORE;bay.add_child(stripe)
	_label(bay,"BayNumber","SERVICE BAY  /  01",Rect2(20,5,690,35),16,LIME)
	var preview:=TextureRect.new()
	preview.name="WorkshopVehicle"
	preview.material=BodyFinish.finish(economy.paint_index(economy.active_id),true)
	preview.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	preview.position=Vector2(230,49);preview.size=Vector2(270,270)
	preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture=car_image.texture
	preview.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var shadow:=TextureRect.new()
	shadow.texture=preview.texture
	shadow.position=preview.position+Vector2(5,7)
	shadow.size=preview.size
	shadow.expand_mode=preview.expand_mode
	shadow.stretch_mode=preview.stretch_mode
	shadow.modulate=Color(0,0,0,.41)
	shadow.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bay.add_child(shadow)
	bay.add_child(preview)
	_workshop_controls(bay,preview,marker)
	var road:=WorkshopParts.rating(vehicle.get("config"))
	_label(content,"WorkshopCar",car_name.text+"   /   "+car_power.text+"    %s %d"%[road["class"],road.score],Rect2(27,481,444,35),19,WHITE)
	var spawn_selected: bool=not marker.is_empty() and str(economy.preferred_garages.get(_garage_world_id(),""))==str(marker.id)
	var spawn_button:=_button(content,"PreferredGarage","PREFERRED SPAWN" if spawn_selected else "SET SPAWN",Rect2(488,481,265,35),_set_garage_spawn)
	spawn_button.disabled=marker.is_empty() or spawn_selected
	spawn_button.tooltip_text="Use this garage on your next solo launch, if a safe road spawn is available."
	_button(content,"GarageUpgrades","PERFORMANCE",Rect2(26,531,356,67),show_section.bind("upgrades"))
	_button(content,"GarageCrew","MANAGE CREW",Rect2(398,531,356,67),show_section.bind("crew"),true)

func refresh_on_open() -> void:
	_preview_courses_ready=true
	_refresh_profile()
	_refresh_car()
	_refresh_map()
	show_section("garage" if garage_mode else "events")

func _refresh_profile() -> void:
	if not is_instance_valid(economy):
		return
	var level: int = economy.player_level()
	var xp: int = economy.player_xp
	var start: int = Progression.player_threshold(level)
	var next_value: int = Progression.player_threshold(mini(level + 1, Progression.MAX_PLAYER_LEVEL))
	var current: int = maxi(0, xp - start)
	var total: int = maxi(1, next_value - start)
	var progress: float = Progression.player_level_progress(xp)
	header_level.text = "DRIVER LV %d" % level
	header_xp.value = progress
	header_money.text = "$ %s" % _money(int(economy.balance))
	driver_level.text = "DRIVER LV %d" % level
	driver_xp.value = progress
	driver_xp_text.text = "%d / %d XP" % [current, total] if level < Progression.MAX_PLAYER_LEVEL else "MAX LEVEL"
	driver_balance.text = "$ %s" % _money(int(economy.balance))
	var district_name := _map_name().to_upper()
	if is_instance_valid(map_hud) and is_instance_valid(vehicle):
		var world: Node2D = map_hud.get("world") as Node2D
		if is_instance_valid(world) and world.has_method("location_at"):
			var location: Dictionary = world.call("location_at", vehicle.global_position)
			district_name = str(location.get("name", district_name))
	driver_district.text = "DISTRICT   /   " + district_name.to_upper()

func _money(value: int) -> String:
	var amount := str(maxi(0, value))
	var groups := ""
	while amount.length() > 3:
		groups = "," + amount.substr(amount.length() - 3, 3) + groups
		amount = amount.substr(0, amount.length() - 3)
	return amount + groups

func _refresh_car() -> void:
	if not is_instance_valid(vehicle):
		return
	var config: VehicleConfig = vehicle.get("config") as VehicleConfig
	if config == null:
		return
	var id: String = str(economy.active_id) if is_instance_valid(economy) else str(config.audio_sample_id)
	var entry: Dictionary = Catalog.find_by_id(id)
	car_name.text = str(entry.get("display_name", "CURRENT VEHICLE"))
	car_level.text = "CAR LV %d" % economy.active_car_level() if is_instance_valid(economy) else "FREE DRIVE"
	car_power.text = "%.0f HP" % (config.engine_power_kw * 1.341022)
	car_drive.text = ["FWD", "RWD", "AWD"][clampi(int(config.drivetrain), 0, 2)]
	car_grip.text = "GRIP %.2f μ" % config.tire_grip
	car_weight.text = "%.0f kg  •  %.0f Nm  •  HEALTH %d" % [config.mass_kg, config.engine_torque_nm, config.max_health_points]
	current_performance.show_stats(PerformanceStats.measure(config),"FITTED")
	var path: String = str(entry.get("texture", ""))
	car_image.material=BodyFinish.finish(int(economy.paint_index(id)) if is_instance_valid(economy) and economy.has_method("paint_index") else 0,true)
	car_image.texture = load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null

func _refresh_map() -> void:
	if is_instance_valid(map_hud):
		if not is_instance_valid(detail_render):
			_build_detail_map()
		if is_instance_valid(detail_render):
			map_image.texture = detail_render.get_texture()
		if is_instance_valid(detail_view) and is_instance_valid(vehicle):
			detail_view.set("player_m", vehicle.global_position / 20.0)
			detail_view.set("player_heading", vehicle.rotation)
			detail_view.set("center_m", vehicle.global_position / 20.0)
			detail_view.call("redraw_map")
			# The HUD updates its normal mini/atlas race guidance separately.
			# Mirror the active race into this independent pause viewport too.
			var race_route: Node2D = detail_view.get("race_overlay") as Node2D
			if is_instance_valid(race_route) and map_hud.has_method("_active_race_navigation"):
				var course: RefCounted = map_hud.call("_active_race_navigation") as RefCounted
				race_route.call("set_guidance", course, vehicle, course != null)
		var waypoint: Node = map_hud.get("waypoints") as Node
		if is_instance_valid(waypoint) and bool(waypoint.get("active")):
			map_status.text = "GPS: " + str(waypoint.get("destination_name"))
		else:
			map_status.text = "Live local roads • select Map for navigation"

func _heading(eyebrow: String, headline: String, subtitle: String) -> void:
	_label(content, "PageEyebrow", eyebrow, Rect2(25, 15, 698, 24), 14, LIME)
	_label(content, "PageHeadline", headline, Rect2(25, 40, 727, 54), 31, WHITE)
	_label(content, "PageSubtitle", subtitle, Rect2(25, 94, 727, 32), 14, MUTED, true)

func _available_events() -> Array[Node]:
	var races: Array[Node] = []
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if is_instance_valid(race) and bool(race.get("available")):
			races.append(race)
	races.sort_custom(func(a: Node, b: Node) -> bool:
		var da: float = _distance_to_event(a)
		var db: float = _distance_to_event(b)
		return da < db if not is_equal_approx(da, db) else str(a.get("race_title")) < str(b.get("race_title")))
	return races

func _distance_to_event(race: Node) -> float:
	if not is_instance_valid(vehicle):
		return INF
	var location: Vector2 = race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")
	return (location - vehicle.global_position / 20.0).length()

func _event_definition(race: Node) -> Dictionary:
	var value: Variant=race.get("definition")
	return value if value is Dictionary else {}

func _is_trial(race: Node) -> bool:
	var details: Dictionary=_event_definition(race)
	if not details.is_empty():
		return str(details.get("category",""))=="time_trial" or str(details.get("race_kind",""))=="time_trial"
	return "time trial" in str(race.get("race_type")).to_lower() or "circuit" in str(race.get("race_type")).to_lower()

func _matches_filter(race: Node) -> bool:
	match event_filter:
		"races":
			return not _is_trial(race) and str(_event_definition(race).get("category","street")) not in ["challenge","championship"]
		"trials":
			return _is_trial(race)
		"challenges":
			return str(_event_definition(race).get("category","")) in ["challenge","championship"]
	return true

func _career_contact() -> Dictionary:
	var contracts := get_tree().get_first_node_in_group("streetbound_contracts")
	if is_instance_valid(contracts) and contracts.has_method("career_contact"):
		return contracts.call("career_contact")
	return {}

func _career_route() -> void:
	var contact := _career_contact()
	if contact.is_empty() or not is_instance_valid(map_hud):
		return
	var waypoints: Node = map_hud.get("waypoints") as Node
	if is_instance_valid(waypoints) and bool(waypoints.call("set_destination",
			Vector2(float(contact.x),float(contact.y)),str(contact.name))):
		show_section("map")
		_refresh_map()

func _show_career() -> void:
	_heading("UNDERGROUND CAREER", "Build Your Reputation",
		"%d finishes   /   %d jobs   /   %d discoveries   /   %d clean escapes   /   %d cars"%[economy.workshop.races,economy.workshop.jobs,economy.workshop.visits.size(),economy.workshop.escapes.size(),economy.owned_count()] if is_instance_valid(economy) else "Finish races and contracts to unlock higher-tier jobs.")
	if not is_instance_valid(economy):
		_label(content,"CareerUnavailable","Career progression is unavailable in this mode.",Rect2(25,150,720,44),18,MUTED)
		return
	var rep_value := int(economy.get("underground_reputation"))
	var state := CrimeCareer.career_state(rep_value)
	var summary := _panel(content,"CareerRank",Rect2(25,137,731,106))
	_label(summary,"RankName",str(state.rank).to_upper(),Rect2(17,8,470,33),23,LIME)
	_label(summary,"Reputation","%d REP" % rep_value,Rect2(520,8,195,33),20,WHITE)
	var bar := _progress(summary,Rect2(17,48,696,12))
	bar.name = "RankProgress"
	bar.value = float(state.progress)
	_label(summary,"NextRank","MAX RANK" if bool(state.max_rank) else "%d REP TO %s (%d TOTAL)" % [
		int(state.remaining),str(state.next_rank).to_upper(),int(state.next_rep)],
		Rect2(17,69,696,29),14,MUTED)
	_button(content,"Championships","CHAMPIONSHIPS",Rect2(536,248,215,35),_series_page,true)
	_label(content,"UnlockHeading","ROBBERY UNLOCKS / AVAILABILITY",Rect2(27,252,496,27),15,LIME)
	var rows := CrimeCareer.robbery_unlocks(rep_value)
	for i in rows.size():
		var row: Dictionary = rows[i]
		var eligible := bool(row.eligible)
		var card := _panel(content,"Robbery_"+str(row.tier),Rect2(26,286+i*44,729,40),
			RacingStyle.PANEL,Color("#48515c"))
		_label(card,"Job",str(row.title),Rect2(12,3,343,34),15,WHITE)
		_label(card,"Requirement","%d REP" % int(row.required_rep),Rect2(365,3,116,34),14,MUTED)
		_label(card,"State","ELIGIBLE" if eligible else "%d REP TO GO" % int(row.remaining),
			Rect2(488,3,225,34),14,LIME if eligible else MUTED)
	_refresh_career_availability()
	var next_features := "BLACK MARKET: %s / %s. CREW: 25 / 120 / 500 REP." % ["BASIC UNLOCKED" if rep_value>=60 else "BASIC 60 REP","ADVANCED UNLOCKED" if rep_value>=250 else "ADVANCED 250 REP"]
	_label(content,"FutureUnlocks",next_features,Rect2(28,511,725,47),13,MUTED,true)
	var contact := _career_contact()
	var route := _button(content,"FindFixer","SET GPS TO UNDERGROUND FIXER",Rect2(28,569,355,49),_career_route,true)
	_button(content,"ManageCrew","MANAGE CREW" if garage_mode else "FIND GARAGE / CREW",Rect2(395,569,356,49),show_section.bind("crew") if garage_mode else menu.route_to_garage,true)
	route.disabled = contact.is_empty() or not is_instance_valid(map_hud) or not is_instance_valid(map_hud.get("waypoints") as Node)
	if route.disabled:
		route.text = "FIXER UNAVAILABLE ON THIS MAP"
		route.tooltip_text = "The current world or game mode has no active robbery contact."

func _refresh_career_availability() -> void:
	if not is_instance_valid(economy):
		return
	var contact := _career_contact()
	var contracts := get_tree().get_first_node_in_group("streetbound_contracts")
	if contact.is_empty() or not is_instance_valid(contracts):
		return
	if not is_instance_valid(content.get_node_or_null("UnlockHeading")):return
	var rep_value := int(economy.get("underground_reputation"))
	for offer in contact.get("properties",{}).get("offers",[]):
		if not offer is Dictionary:
			continue
		var label := content.get_node_or_null("Robbery_"+str(offer.get("robbery_tier",""))+"/State") as Label
		if label==null or rep_value<CrimeCareer.required_rep(offer):
			continue
		var state: Dictionary = contracts.call("robbery_availability",offer)
		var reason := CrimeCareer.availability_text(state)
		label.text = "AVAILABLE" if reason.is_empty() else reason
		label.add_theme_color_override("font_color",LIME if reason.is_empty() else MUTED)
		label.tooltip_text = "Availability only; equipped vehicle capacity is checked at the contact."

func _crew_management_available() -> bool:
	if not garage_mode or not menu.garage_access_allowed():return false
	for contract in get_tree().get_nodes_in_group("streetbound_contracts"):
		if not (contract.get("active") as Dictionary).is_empty():
			return false
	for police in get_tree().get_nodes_in_group("streetbound_police"):
		if int(police.get("wanted_level"))>0:
			return false
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if str(race.get("state")) in ["countdown","running"]:
			return false
	return true

func _crew_action(id: String) -> void:
	if not is_instance_valid(economy) or not _crew_management_available():
		return
	if economy.hired_crew.has(id):
		economy.toggle_preferred_crew(id)
	else:
		economy.hire_crew(id,_garage_world_id(),_current_garage())
	_refresh_profile()
	show_section("crew")

func _show_crew() -> void:
	_heading("UNDERGROUND CAREER", "Hire and Assign Crew",
		"Robbery crew: assign up to three. Priority fills job seats; default crew fill the rest.")
	if not is_instance_valid(economy):
		return
	var allowed := _crew_management_available()
	var assigned: Array = economy.preferred_crew
	_label(content,"CrewCount","ASSIGNED %d / 3  /  %s" % [assigned.size(),"AVAILABLE" if allowed else "FINISH ACTIVE EVENT FIRST"],Rect2(27,132,724,29),15,LIME)
	for i in CrimeCareer.CREW_ORDER.size():
		var id: String = CrimeCareer.CREW_ORDER[i]
		var member: Dictionary = CrimeCareer.CREW[id]
		var hired: bool = economy.hired_crew.has(id)
		var level := CrimeCareer.crew_level(int(economy.hired_crew.get(id,0)))
		var card := _panel(content,"Crew_"+id,Rect2(25,165+i*68,731,67))
		var portrait:=CrewPortraits.make_rect("Portrait",Rect2(7,7,53,53),id)
		card.add_child(portrait)
		var xp:=int(economy.hired_crew.get(id,0))
		_label(card,"Member",str(member.name)+" / "+str(member.role)+" / LV "+str(level),
			Rect2(72,1,397,22),15,WHITE)
		var effects:=_label(card,"Effects",CrewEffects.effect_text(id,xp),Rect2(72,24,397,22),14,TEAL)
		effects.tooltip_text=CrewEffects.explanation(id,xp)
		var detail := "%d%% CUT / %d REP / %s" % [roundi(float(member.cut)*100),int(CrimeCareer.CAREER_ACCESS[member.gate]),"$"+_money(int(economy.crew_hire_fee(id,_garage_world_id(),_current_garage())))]
		if hired:
			detail = "%d%% CUT / %d XP / %s" % [roundi(float(member.cut)*100),int(economy.hired_crew[id]),"PRIORITY "+str(assigned.find(id)+1) if assigned.has(id) else "RESERVE"]
		_label(card,"Detail",detail,Rect2(72,47,397,19),12,MUTED)
		var status: String = economy.crew_hire_status(id,_garage_world_id(),_current_garage())
		var caption := "UNASSIGN" if assigned.has(id) else ("ASSIGN" if hired else ("HIRE" if status=="ready" else status.to_upper().replace("_"," ")))
		var action := _button(card,"Action",caption,Rect2(482,9,235,45),_crew_action.bind(id))
		action.disabled = not allowed or (not hired and status!="ready") or (hired and not assigned.has(id) and assigned.size()>=3)
		action.tooltip_text = CrewEffects.explanation(id,xp)
	_button(content,"BackCareer","BACK TO CAREER",Rect2(25,582,731,46),show_section.bind("garage" if garage_mode else "career"))

func _show_events() -> void:
	filter_buttons.clear()
	_heading("EVENTS", "EVENTS / RACE FINDER",
		"Discover races, trials and career challenges. Select an event to set GPS.")
	var tabs := [["all", "All Events"], ["races", "Races"], ["trials", "Time Trials"], ["challenges", "Challenges"]]
	for i in tabs.size():
		var key: String = tabs[i][0]
		var button := _button(content, "Filter_" + key, str(tabs[i][1]),
			Rect2(24 + i * 136, 145, 130, 37), _set_event_filter.bind(key))
		button.add_theme_font_size_override("font_size", 14)
		filter_buttons[key] = button
	_label(content, "EventCount", "%d AVAILABLE" % _available_events().size(),
		Rect2(614, 151, 138, 27), 12, MUTED)
	var scroller := ScrollContainer.new()
	scroller.name = "EventScroller"
	scroller.position = Vector2(23, 198)
	scroller.size = Vector2(736, 422)
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroller.mouse_filter = Control.MOUSE_FILTER_STOP
	content.add_child(scroller)
	events_list = VBoxContainer.new()
	events_list.name = "EventRows"
	events_list.custom_minimum_size.x = 714
	events_list.add_theme_constant_override("separation", 12)
	scroller.add_child(events_list)
	_populate_event_rows()

func _set_event_filter(value: String) -> void:
	event_filter = value
	_populate_event_rows()

func _populate_event_rows() -> void:
	if not is_instance_valid(events_list):
		return
	for child in events_list.get_children():
		events_list.remove_child(child)
		child.queue_free()
	event_rows.clear()
	for key in filter_buttons:
		var tab: Button = filter_buttons[key]
		var active: bool = str(key) == event_filter
		tab.add_theme_stylebox_override("normal", _skin(
			LIME if active else Color("#252b33"),
			LIME if active else Color("#48515c"), 10))
		tab.add_theme_color_override("font_color", DARK if active else WHITE)
	var filtered: Array[Node] = []
	for race in _available_events():
		if _matches_filter(race):
			filtered.append(race)
	if filtered.is_empty():
		_label(events_list, "NoEvents",
			"No events in this category yet. Try another filter.",
			Rect2(14, 32, 694, 100), 18, MUTED, true)
		return
	for race in filtered:
		_event_card(race)

func _race_route(race: Node) -> PackedVector2Array:
	if race.has_method("preview_course"):
		return race.call("preview_course") if _preview_courses_ready else PackedVector2Array()
	var navigator: RefCounted = race.get("navigation") as RefCounted
	if is_instance_valid(navigator):
		var data: Variant = navigator.get("points_m")
		if data is PackedVector2Array:
			return data
	var origin: Variant = race.get("start_m")
	var direction: Variant = race.get("direction")
	if origin is Vector2 and direction is Vector2 and direction.length_squared() > 0.5:
		return PackedVector2Array([origin, origin + direction * 402.336])
	return PackedVector2Array()

func _event_card(race: Node) -> void:
	var row := _button(events_list, "Event_" + str(race.get_instance_id()), "",
		Rect2(Vector2.ZERO, Vector2(714, 160)), _route_event.bind(race))
	row.custom_minimum_size = Vector2(714, 160)
	row.clip_contents=true
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.tooltip_text = "Set GPS to " + str(race.get("race_title"))
	row.add_theme_stylebox_override("normal", _skin(RacingStyle.PANEL, Color("#48515c"), 12))
	row.add_theme_stylebox_override("hover", _skin(Color("#343d47"), LIME, 12))
	event_rows.append(row)
	var thumb := Control.new()
	thumb.name = "ActualRaceRouteGraphic"
	thumb.set_script(RouteGraphic)
	thumb.position = Vector2(8, 8)
	thumb.size = Vector2(250, 144)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(thumb)
	var route:=_race_route(race)
	var navigator: RefCounted=race.get("navigation") as RefCounted
	var loop: bool=bool(navigator.get("closed")) if navigator!=null else false
	var definition: Dictionary=_event_definition(race)
	if not definition.is_empty():loop=str(definition.get("mode",""))=="circuit"
	var gates:=PackedVector2Array()
	if race.has_method("preview_course"):gates=race.get("checkpoints")
	var map_model: RefCounted=map_hud.get("model") as RefCounted if is_instance_valid(map_hud) else null
	if map_model==null and _preview_courses_ready:map_model=RouteGraphic.model_for(race.get("world"))
	thumb.call("set_course",route,loop,map_model,gates)
	var heading := str(race.get("race_title"))
	_label(row, "EventName", heading, Rect2(273, 12, 292, 36), 20)
	var label_type: String=str(race.get("race_type")).to_upper()
	if not definition.is_empty():
		label_type=str(definition.get("category","street")).to_upper()+"  /  CHOOSE DIFFICULTY"
	_label(row, "EventType",label_type,
		Rect2(273, 51, 291, 22), 12, LIME)
	var length_m:=0.0
	for i in range(1,route.size()):length_m+=route[i-1].distance_to(route[i])
	if loop and route.size()>2:length_m+=route[-1].distance_to(route[0])
	length_m*=float(definition.get("laps",1))
	var distance := _distance_to_event(race)
	var distance_text: String="COURSE %.2f MI" % (length_m/1609.344) if length_m>0 else "COURSE UNAVAILABLE"
	_label(row, "EventDetails", "%s   •   %.1f MI AWAY" %
		[distance_text, distance / 1609.344],
		Rect2(273, 84, 291, 23), 12, MUTED)
	_label(row, "SetDestination", "SELECT TO SET GPS",
		Rect2(273, 121, 291, 22), 12, TEAL)
	_label(row, "PayoutTitle", "REWARDS", Rect2(589, 41, 115, 19), 11, MUTED)
	var rewards := "PRACTICE"
	var note: String="NO PAYOUT"
	if not definition.is_empty():
		var wallet: Object=economy
		var world_id: String=str(race.get("world_id"))
		var wins: int=int(wallet.completed_event_count(EventRules.event_key(world_id,str(definition.id)))) if wallet!=null else 0
		var restriction: String=str(race.call("_lock_reason")) if race.has_method("_lock_reason") else ""
		rewards="LOCKED" if not restriction.is_empty() else "COMPLETED" if wins>0 and not bool(definition.get("repeatable",true)) else "CASH + XP"
		note="WIN %d"%wins if restriction.is_empty() else "SEE REQUIREMENTS"
		if not restriction.is_empty():
			row.tooltip_text=restriction+" / "+row.tooltip_text
		elif wins==0 and (int(definition.get("first_win_reward_cash",0))>0 or int(definition.get("first_win_reward_player_xp",0))>0):
			note="FIRST WIN BONUS"
	_label(row, "PayoutValue",rewards,Rect2(579, 67, 127, 28), 14, LIME)
	_label(row, "PayoutExplanation",note,Rect2(579, 102, 127, 20), 11, MUTED)

func _route_event(race: Node) -> void:
	if not is_instance_valid(race) or not is_instance_valid(map_hud):
		return
	var waypoints: Node = map_hud.get("waypoints") as Node
	if is_instance_valid(waypoints):
		waypoints.call("set_destination",race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m"),str(race.get("race_title")),int(race.get("interaction_layer")) if race.get("interaction_layer")!=null else 0)
	_refresh_map()
	show_section("map")

func _show_map() -> void:
	_heading("MAP", "Explore "+_map_name(),
		"Preview the live road network. Choose an event to navigate to its starting marker.")
	_panel(content, "MapPreviewPanel", Rect2(24, 147, 493, 458),
		Color("#1c222a"), Color("#48515c"))
	var preview := TextureRect.new()
	preview.name = "InteractiveAreaPreview"
	preview.position = Vector2(35, 157)
	# Without IGNORE_SIZE, TextureRect grows to the 960x880 source
	# texture's minimum size and spills outside the central map panel.
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.texture = map_image.texture
	preview.size = Vector2(471, 435)
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	preview.clip_contents = true
	map_full_preview = preview
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(preview)
	_label(content, "MapOrientation", "N ↑   /   LIVE LOCAL STREETS",
		Rect2(45, 560, 280, 22), 12, LIME)
	_label(content, "MapHelp", "GPS DESTINATION", Rect2(534, 156, 207, 26), 13, LIME)
	var waypoint: Node = map_hud.get("waypoints") as Node if is_instance_valid(map_hud) else null
	var destination := "No waypoint selected"
	if is_instance_valid(waypoint) and bool(waypoint.get("active")):
		destination = str(waypoint.get("destination_name"))
	_label(content, "DestinationName", destination,
		Rect2(535, 187, 210, 56), 16, WHITE, true)
	_label(content, "DestinationHelp",
		"Choose an event to set GPS.\nResume to follow the route.",
		Rect2(535, 264, 204, 72), 13, MUTED, true)
	_button(content, "MapShowEvents", "BROWSE EVENTS",
		Rect2(535, 351, 207, 49), _navigate.bind("events"), true)
	var clear := _button(content, "ClearWaypoint", "CLEAR WAYPOINT",
		Rect2(535, 414, 207, 44), _clear_destination)
	clear.disabled = not is_instance_valid(waypoint) or not bool(waypoint.get("active"))
	_button(content, "FullAtlas", "OPEN FULL ATLAS",
		Rect2(535, 480, 207, 46), _open_full_atlas)

func _clear_destination() -> void:
	if is_instance_valid(map_hud):
		var waypoint: Node = map_hud.get("waypoints") as Node
		if is_instance_valid(waypoint):
			waypoint.call("clear_destination")
	_refresh_map()
	show_section("map")

func _open_full_atlas() -> void:
	if is_instance_valid(map_hud):
		menu.resume_game()
		map_hud.set("large", true)

## The same catalog and price keys used by the real dealership menu.
## No static car or dealership list is maintained by the pause UI.
static func _car_price_less(a: Dictionary, b: Dictionary) -> bool:
	var price_a := int(a.get("price_usd", 0))
	var price_b := int(b.get("price_usd", 0))
	if price_a != price_b:
		return price_a < price_b
	var name_a := str(a.get("display_name", "")).to_lower()
	var name_b := str(b.get("display_name", "")).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return str(a.get("id", "")) < str(b.get("id", ""))


func _sorted_cars() -> Array[Dictionary]:
	# Catalog.all() is a live roster, including authoring/test additions
	# and removals. Keep the cheap cached order only while its references
	# and exact comparison keys still match, not just its initial size.
	var catalog:=Catalog.all()
	var changed:=catalog.size()!=_car_sort_sources.size()
	if not changed:
		for i in catalog.size():
			var entry:Dictionary=catalog[i]
			var keys:Array=_car_sort_keys[i]
			if not is_same(entry,_car_sort_sources[i]) or \
					str(entry.get("id",""))!=keys[0] or int(entry.get("price_usd",0))!=keys[1] or \
					str(entry.get("display_name","")).to_lower()!=keys[2]:
				changed=true
				break
	if changed:
		_sorted_car_entries.clear()
		_car_sort_sources.clear()
		_car_sort_keys.clear()
		for entry in catalog:
			_car_sort_sources.append(entry)
			_car_sort_keys.append([str(entry.get("id","")),int(entry.get("price_usd",0)),str(entry.get("display_name","")).to_lower()])
			_sorted_car_entries.append(entry)
		_sorted_car_entries.sort_custom(_car_price_less)
	# Preserve the browser's prior independent array result; callers can
	# inspect or reorder it without mutating the cached roster order.
	return _sorted_car_entries.duplicate()


func _car_dealership_site(entry: Dictionary) -> Dictionary:
	if not is_instance_valid(map_hud):return {}
	var world:Node2D=map_hud.get("world") as Node2D
	if not is_instance_valid(world):return {}
	var manager:Node2D=world.get("dealerships") as Node2D
	var id:=str(entry.get("id",""))
	var canonical:=str(entry.get("dealership_id",""))
	var candidates:Array[Dictionary]=[]
	if is_instance_valid(manager):
		# Keep a genuine canonical forecourt when it actually sells this
		# model. Otherwise find other active, explicitly stocked showrooms.
		for site:Dictionary in manager.get("sites"):
			var parking:Variant=site.get("parking_m",[])
			if not parking is Array or parking.size()!=2:continue
			var sells:bool=DealerConfig.sells(site,id)
			if not sells:continue
			if str(site.id)==canonical:return site
			candidates.append(site)
	var marker_source:Node=map_hud.get("marker_source") as Node
	if is_instance_valid(marker_source):
		for marker:Dictionary in marker_source.get("markers"):
			if str(marker.get("type",""))!="dealership" or not marker_source.call("_enabled",marker):continue
			var properties:Dictionary=marker.get("properties",{})
			# Exactly the same manual shop admission as AuthoredMapMarkers.
			# A linked marker opens its physical forecourt, never a different
			# invented inventory or a stockless template.
			if not str(properties.get("dealer_id","")).is_empty() or not DealerConfig.sells({"inventory_mode":"manual","inventory":properties.get("dealer_inventory",[])},id):continue
			var position:=Vector2(float(marker.x),float(marker.y))
			if not MarkerRules.contains_interaction(marker,position):
				var poly:=MarkerRules.interaction_polygon(marker)
				var triangles:=Geometry2D.triangulate_polygon(poly)
				var largest:=0.0;var best:=Vector2.INF
				for i in range(0,triangles.size(),3):
					var a:=poly[triangles[i]];var b:=poly[triangles[i+1]];var c:=poly[triangles[i+2]]
					var area:=absf((b-a).cross(c-a))
					if area>largest:largest=area;best=(a+b+c)/3.0
				if not best.is_finite():continue
				position+=best
			candidates.append({"id":"point-"+str(marker.id),"name":str(marker.name),
				"inventory_mode":"manual","inventory":properties.dealer_inventory,
				"parking_m":[position.x,position.y],"road_layer":int(properties.get("road_layer",0))})
	var at:Vector2=vehicle.global_position/20.0 if is_instance_valid(vehicle) else Vector2.ZERO
	var nearest:Dictionary={};var distance:=INF
	for site in candidates:
		var point:=Vector2(float(site.parking_m[0]),float(site.parking_m[1]))
		var gap:=point.distance_squared_to(at)
		if gap<distance or (is_equal_approx(gap,distance) and str(site.id)<str(nearest.get("id",""))):
			nearest=site;distance=gap
	return nearest


func _show_cars() -> void:
	_heading("FIND CARS", "Browse Every Car",
		"Stock ratings 1–10 (weight ↑ means lighter). Select a car for GPS directions to its dealer.")
	car_search = LineEdit.new()
	car_search.name = "CarSearch"
	car_search.placeholder_text = "Search car, dealer, year or tag…"
	car_search.position = Vector2(25, 150)
	car_search.size = Vector2(521, 42)
	RacingStyle.field(car_search)
	car_search.add_theme_font_size_override("font_size", 16)
	content.add_child(car_search)
	car_count_label = _label(content, "CarCount", "",
		Rect2(562, 153, 190, 34), 12, LIME)
	car_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	car_filters=Filters.new()
	car_filters.configure(car_search,"catalog")
	car_filters.position=Vector2(25,195)
	car_filters.size=Vector2(734,36)
	content.add_child(car_filters)
	car_filters.set_catalog(Catalog.all())
	car_filters.changed.connect(func():_filter_cars(car_search.text))
	car_empty_label=_label(content,"CarNoMatches","No matching cars. Clear filters to see the catalogue.",Rect2(25,250,710,32),15,MUTED)
	car_empty_label.hide()
	car_scroller = ScrollContainer.new()
	car_scroller.name = "CarScroller"
	car_scroller.position = Vector2(24, 242)
	car_scroller.size = Vector2(735, 381)
	car_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	car_scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	car_scroller.mouse_filter = Control.MOUSE_FILTER_STOP
	content.add_child(car_scroller)
	var rows := VBoxContainer.new()
	rows.name = "CarRows"
	rows.custom_minimum_size.x = 712
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 9)
	car_scroller.add_child(rows)
	car_row_parent = rows
	car_load_more = _button(rows, "CarLoadMore", "SHOW MORE CARS",
		Rect2(Vector2.ZERO, Vector2(710, 45)), _append_car_batch)
	car_load_more.custom_minimum_size = Vector2(710, 45)
	car_load_more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	car_search.text_changed.connect(_filter_cars)
	_filter_cars("")


func _add_car_row(parent: VBoxContainer, entry: Dictionary) -> void:
	var site := _car_dealership_site(entry)
	var row := _button(parent, "Car_" + str(entry.get("id", "")).replace("-", "_"), "",
		Rect2(Vector2.ZERO, Vector2(710, 138)),
		_route_to_car_dealership.bind(str(entry.get("id", ""))))
	row.custom_minimum_size = Vector2(710, 138)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_stylebox_override("normal", _skin(RacingStyle.PANEL, Color("#48515c"), 11))
	row.add_theme_stylebox_override("hover", _skin(Color("#343d47"), LIME, 11))
	var thumbnail_back := ColorRect.new()
	thumbnail_back.position = Vector2(10, 9)
	thumbnail_back.size = Vector2(102, 76)
	thumbnail_back.color = Color("#252b33")
	thumbnail_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(thumbnail_back)
	var picture := TextureRect.new()
	picture.name = "CarPreview"
	picture.position = Vector2(13, 11)
	picture.size = Vector2(96, 72)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(picture)
	_label(row, "CarName", str(entry.get("display_name", "Unknown vehicle")),
		Rect2(122, 8, 375, 28), 18, WHITE)
	var tag_row:=Filters.tag_row(entry)
	tag_row.position=Vector2(122,35)
	tag_row.size=Vector2(372,21)
	row.add_child(tag_row)
	var data:Dictionary=PerformanceStats.stock(entry)
	_label(row, "CarSpecs", "%.0f HP  ·  %.0f Nm  ·  %.0f kg  ·  %.2f μ"%[
		data.power_hp,data.torque_nm,data.mass_kg,data.tire_grip],
		Rect2(122, 61, 372, 21), 12, MUTED)
	_label(row,"CarRatings",PerformanceStats.summary(data),
		Rect2(122, 83, 372, 22), 11, WHITE)
	row.tooltip_text="STOCK 1–10  /  "+PerformanceStats.EXPLAIN
	var dealer_name := str(site.get("name", "Dealership unavailable"))
	_label(row, "CarDealer", dealer_name,
		Rect2(122, 109, 372, 23), 13, TEAL if not site.is_empty() else MUTED)
	var price := _label(row, "CarPrice", "$" + _money(int(entry.get("price_usd", 0))),
		Rect2(507, 8, 180, 30), 20, LIME)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var status := "AVAILABLE"
	if is_instance_valid(economy):
		if economy.owns(str(entry.get("id", ""))):
			status = "OWNED"
		elif not economy.can_buy_at_level(entry):
			status = "UNLOCK AT LV %d" % economy.required_player_level(entry)
		elif not economy.can_afford(entry):
			status = "SAVE UP TO BUY"
	var meta:=_label(row,"CarTypeHealth","%s · CLASS %s · H %d"%[str(entry.get("drivetrain","—")),SelectionMeta.stock_class(entry),int(entry.get("max_health_points",2000))],
		Rect2(501,111,186,18),11,MUTED)
	meta.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	meta.tooltip_text="Drivetrain • stock class • structural health"
	var status_label := _label(row, "CarStatus", status,
		Rect2(501, 43, 186, 18), 12, MUTED)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var action := _label(row, "CarAction",
		"SET GPS TO DEALER" if not site.is_empty() else "NO DEALER FOUND",
		Rect2(503, 67, 184, 19), 12, TEAL)
	action.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.disabled = site.is_empty() or not is_instance_valid(map_hud) or \
		not is_instance_valid(map_hud.get("waypoints") as Node)
	row.tooltip_text = "Route to %s to find %s" % [
		dealer_name, str(entry.get("display_name", ""))] if not row.disabled else \
		"No active dealership location for this car"
	row.tooltip_text+="\n"+" · ".join(SelectionMeta.tags(entry))
	car_rows.append({"row": row, "entry": entry, "site": site,
		"photo": picture, "thumb_loaded": false})


func _filter_cars(query: String) -> void:
	if not is_instance_valid(car_count_label) or not is_instance_valid(car_row_parent):return
	var chosen:Dictionary=car_filters.values() if is_instance_valid(car_filters) else {}
	for item in car_rows:
		var old_row:Button=item.row
		car_row_parent.remove_child(old_row)
		old_row.queue_free()
	car_rows.clear()
	car_filtered.clear()
	var needs_class:=SelectionMeta.requires_class(query,chosen)
	for entry in _sorted_cars():
		var site:=_car_dealership_site(entry)
		var owned:bool=is_instance_valid(economy) and economy.owns(str(entry.id))
		var can_buy:bool=is_instance_valid(economy) and not owned and economy.can_buy_at_level(entry) and economy.can_afford(entry)
		if SelectionMeta.matches(entry,SelectionMeta.stock_class(entry) if needs_class else "",query,chosen,owned,can_buy,str(site.get("name",""))):
			car_filtered.append(entry)
	car_count_label.text="%d / %d CARS"%[car_filtered.size(),Catalog.all().size()]
	if is_instance_valid(car_empty_label):car_empty_label.visible=car_filtered.is_empty()
	car_scroller.scroll_vertical=0
	_append_car_batch()

func _append_car_batch() -> void:
	if not is_instance_valid(car_row_parent) or not is_instance_valid(car_load_more):
		return
	var start := car_rows.size()
	var finish := mini(start + CAR_BATCH_SIZE, car_filtered.size())
	_car_thumbs_dirty=true
	for index in range(start, finish):
		_add_car_row(car_row_parent, car_filtered[index])
	car_row_parent.move_child(car_load_more, car_row_parent.get_child_count() - 1)
	car_load_more.visible = finish < car_filtered.size()
	car_load_more.text = "SHOW MORE CARS  /  %d REMAINING" % (car_filtered.size() - finish)


func _set_car_dealer_waypoint(id: String) -> bool:
	var entry: Dictionary = Catalog.find_by_id(id)
	if entry.is_empty() or not is_instance_valid(map_hud):return false
	var site := _car_dealership_site(entry)
	if site.is_empty():return false
	var waypoints: Node = map_hud.get("waypoints") as Node
	if not is_instance_valid(waypoints):return false
	var parking: Array = site.get("parking_m", [])
	var destination := Vector2(float(parking[0]), float(parking[1]))
	# Target the real active dealer's parking spot, not its building center.
	return bool(waypoints.call("set_destination", destination, str(site.get("name", "")),int(site.get("road_layer",0))))

# The old internal dashboard browser remains as a programmatic compatibility
# view for older test/tool callers; visible navigation uses the Cars tabs.
func _route_to_car_dealership(id: String) -> void:
	if _set_car_dealer_waypoint(id):
		_refresh_map()
		show_section("map")


func _process(_dt: float) -> void:
	if section=="career" and is_visible_in_tree():
		var now := int(Time.get_unix_time_from_system())
		if now!=_career_second:
			_career_second = now
			_refresh_career_availability()
		return
	if section != "cars" or not is_visible_in_tree() or not is_instance_valid(car_scroller):
		return
	# Extend the row window when the player scrolls toward its end.
	if is_instance_valid(car_load_more) and car_load_more.visible:
		var bar: VScrollBar = car_scroller.get_v_scroll_bar()
		if bar.value + bar.page >= bar.max_value - 100.0:
			_append_car_batch()
	var visible_area := car_scroller.get_global_rect().grow(45.0)
	var offset:=car_scroller.scroll_vertical
	if not _car_thumbs_dirty and visible_area==_last_thumb_rect and offset==_last_thumb_scroll:return
	_last_thumb_rect=visible_area
	_last_thumb_scroll=offset
	_car_thumbs_dirty=false
	var created:=false
	for item in car_rows:
		var row: Button = item.row
		if not row.visible or not visible_area.intersects(row.get_global_rect()) or \
				bool(item.get("thumb_loaded", false)):
			continue
		var entry: Dictionary = item.entry
		var path := str(entry.get("texture", ""))
		# Exported textures are remapped resources; their raw PNGs need not
		# exist in the pack. Match the actual texture loader, not FileAccess.
		if path.is_empty() or not ResourceLoader.exists(path, "Texture2D"):
			item["thumb_loaded"]=true
			continue
		if not car_thumbnail_cache.has(path):
			if created:
				_car_thumbs_dirty=true
				continue
			created=true
			item["thumb_loaded"]=true
			var thumbnail:=VehicleThumbnail.texture(path,Vector2(96,72),4)
			if thumbnail==null:continue
			car_thumbnail_cache[path]=thumbnail
		(item.photo as TextureRect).texture = car_thumbnail_cache.get(path) as Texture2D
		item["thumb_loaded"]=true


func _show_upgrades() -> void:
	_heading("UPGRADES", "PERFORMANCE LAB",
		"Installed parts affect your active car. The existing upgrades screen remains available.")
	var card := _panel(content, "UpgradeInfo", Rect2(26, 161, 726, 356),
		Color("#1c222a"), Color("#48515c"))
	_label(card, "UpgradeName", car_name.text,
		Rect2(24, 22, 657, 38), 26)
	_label(card, "UpgradePower", "POWER     " + car_power.text,
		Rect2(25, 75, 648, 32), 19, LIME)
	_label(card, "UpgradeGrip", car_grip.text,
		Rect2(25, 118, 648, 31), 18, MUTED)
	_label(card, "UpgradeTip", "Compare actual power, torque and handling before equipping.\nManage installed parts, dyno curves and owned inventory.",
		Rect2(25, 183, 655, 62), 16, WHITE, true)
	var launch := _button(card, "LaunchUpgrades", "OPEN PERFORMANCE LAB",
		Rect2(25, 280, 656, 50), _open_upgrades, true)
	launch.disabled = not is_instance_valid(upgrades)
	if launch.disabled:
		launch.tooltip_text = "The upgrade overlay is unavailable in this mode."

func _open_upgrades() -> void:
	if is_instance_valid(upgrades):
		if garage_mode:menu.open_garage_upgrades()
		else:
			menu.resume_game()
			upgrades.call("open_menu")

func _show_more() -> void:
	_heading("MORE", "Game Options",
		"Existing game modes and tools remain available from the pause hub.")
	var actions := [
		["MULTIPLAYER", "Local split-screen and online multiplayer status", "nav.multiplayer"],
		["MAP BUILDER", "Edit and test your world (development builds)", "game.map_editor"],
		["MAIN MENU", "Return to the Streetbound title screen", "nav.main_menu"]
	]
	for i in actions.size():
		var action: String = actions[i][2]
		var card := _panel(content, "MoreRow_%d" % i,
			Rect2(29, 164 + i * 113, 721, 98),
			RacingStyle.PANEL, Color("#48515c"))
		_label(card, "Description", str(actions[i][1]),
			Rect2(22, 54, 485, 29), 13, MUTED)
		var button := _button(card, "MoreAction", str(actions[i][0]),
			Rect2(20, 11, 674, 42), _more_action.bind(action))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if action == "game.map_editor":
			button.disabled = not bool(menu.map_editor_available) or bool(menu.split_screen_active)
	if is_instance_valid(menu.active_race()):
		var end_race := _button(content, "QuitRace", "QUIT CURRENT RACE",
			Rect2(30, 529, 713, 49), menu._quit_active_race)
		end_race.add_theme_color_override("font_color", Color("#f5bda6"))

func _more_action(action: String) -> void:
	menu._handle_action(action, {})

func _series_page()->void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	var tour:Dictionary=economy.tour
	var series=preload("res://scripts/vehicle/overdrive_series.gd")
	_heading("CAREER   /   %d TITLES"%tour.titles,"Championships",
		"%d wins    ·    %d parts    ·    %d legendary    ·    Best finish class %s    ·    %d pending"%[tour.victories,tour.parts,tour.legendary,["E","D","C","B","A","S"][tour.grade],economy.inbox.count])
	var y:=135
	for title in series.TEMPLATES:
		var spec:Dictionary=series.TEMPLATES[title]
		var running:bool=tour.active==title
		var unlocked:bool=economy.player_level()>=spec.level
		var rank:String=["","","","Expert+ ","Endgame "][spec.get("rank",0)]
		var step:=int(tour.progress.get(title,0))
		var line:="%s    %d/%d    ·    %s%s    ·    %d titles"%[title,step,spec.steps.size(),rank,series.next_step(tour,title),tour.wins.get(title,0)]
		_label(content,"Stage"+str(y),line,Rect2(28,y,520,37),15,LIME if running else WHITE)
		var action:=_button(content,"Join"+str(y),"PAUSE" if running else "TRACK" if unlocked else "LEVEL %d"%spec.level,Rect2(558,y,194,37),_track_series.bind("" if running else title),running)
		action.disabled=not unlocked
		action.tooltip_text=" → ".join(spec.steps)
		y+=44
	_label(content,"StageHint","Win a race or finish a paid job in order. Switching preserves progress. The final stage awards the maximum enabled part count.",Rect2(28,540,715,44),14,MUTED,true)
	_button(content,"BackCareer","BACK TO CAREER",Rect2(28,592,250,38),show_section.bind("career"))

func _track_series(title:String)->void:
	if economy.select_series(title):_series_page()

func _map_name() -> String:
	if is_instance_valid(map_hud) and is_instance_valid(map_hud.get("world")):
		return str(map_hud.world.data.get("name","Streetbound"))
	return str(preload("res://scripts/world/world_publication.gd").current().name)
