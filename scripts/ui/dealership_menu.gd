extends CanvasLayer
## Location-gated dealership storefront. Browse only while parked at the
## relevant real shop; purchases unlock vehicles for use from an owned garage.
# Explicit script dependency: class_name lookups are not reliable before Godot imports.
const OwnershipModel = preload("res://scripts/vehicle/vehicle_ownership.gd")
const VehicleThumbnail=preload("res://scripts/ui/vehicle_thumbnail.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const DealerConfig = preload("res://scripts/world/dealership_config.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const PPM := 20.0
const SAFE_MARGIN := 28.0
const CARD_WIDTH := 266.0
const PerformanceStats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const Filters=preload("res://scripts/ui/vehicle_selection_filters.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
const GRID_GAP := 12.0
const SCROLL_RESERVE := 24.0
var manager: Node2D
var player: VehicleController2D
var economy: OwnershipModel
var overlay: Control
var launch_button: Button
var heading: Label
var tier_label: Label
var wallet: Label
var driver_level: Label
var finance_panel: PanelContainer
var search: LineEdit
var vehicle_filters:HBoxContainer
var count_label: Label
var feedback: Label
var grid: GridContainer
var scroll: ScrollContainer
var spotlight: Dictionary={}
var gallery: HBoxContainer
var main_column:VBoxContainer
var cards: Array[Dictionary] = []
var _thumb_cache: Dictionary = {}
var _rendered_stock: Array[String] = []
var _clock := 0.0
var _last_thumbnail_scroll:=-1
var _thumbnail_scroll_cooldown:=0.0
var _active_shop: Dictionary = {}
var _paused_here := false
var _marker_access: Callable
var _marker_shop:=false


func _ready() -> void:
	name = "DealershipMenu"
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	launch_button = Button.new()
	launch_button.name = "OpenDealership"
	launch_button.position = Vector2(410,72)
	launch_button.custom_minimum_size = Vector2(345,42)
	launch_button.text = "DEALERSHIP"+str(get_node("/root/Controls").shortcut_suffix("interact"))
	RacingStyle.button(launch_button,true,16)
	launch_button.pressed.connect(open_menu)
	add_child(launch_button)
	overlay = Control.new()
	overlay.name = "DealershipOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var background := ColorRect.new()
	background.color = RacingStyle.INK
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(background)
	var margins := MarginContainer.new()
	margins.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:
		margins.add_theme_constant_override("margin_" + side, int(SAFE_MARGIN))
	overlay.add_child(margins)
	var vertical := VBoxContainer.new()
	main_column=vertical
	vertical.add_theme_constant_override("separation",12)
	margins.add_child(vertical)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation",16)
	vertical.add_child(top)
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation",3)
	top.add_child(identity)
	heading=Label.new()
	heading.name="DealerTitle"
	heading.text="STREETBOUND / DEALERSHIP"
	heading.add_theme_font_size_override("font_size",34)
	heading.add_theme_color_override("font_color",RacingStyle.ACCENT)
	heading.clip_text=true
	heading.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	identity.add_child(heading)
	tier_label=Label.new()
	tier_label.name="DealerClass"
	tier_label.add_theme_font_size_override("font_size",21)
	tier_label.add_theme_color_override("font_color",Color("#ffbc7b"))
	tier_label.clip_text=true
	identity.add_child(tier_label)
	var underline := ColorRect.new()
	underline.name="DealerUnderline"
	underline.color=RacingStyle.ACCENT
	underline.custom_minimum_size.y=3
	underline.mouse_filter=Control.MOUSE_FILTER_IGNORE
	identity.add_child(underline)
	var close := Button.new()
	close.name="BackToDriving"
	close.text="BACK TO DRIVING [ESC]"
	close.custom_minimum_size=Vector2(205,42)
	close.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
	RacingStyle.button(close,false,15)
	close.pressed.connect(close_menu)
	top.add_child(close)
	var finance := HBoxContainer.new()
	finance.add_theme_constant_override("separation",16)
	vertical.add_child(finance)
	finance_panel=PanelContainer.new()
	finance_panel.name="PlayerFinance"
	var finance_style := RacingStyle.surface(RacingStyle.PANEL,RacingStyle.EDGE,6)
	finance_style.set_content_margin_all(10)
	finance_style.border_width_left=3
	finance_style.border_color=RacingStyle.ACCENT
	finance_panel.add_theme_stylebox_override("panel",finance_style)
	finance.add_child(finance_panel)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation",24)
	finance_panel.add_child(stats)
	wallet=_stat_value(stats,"BALANCE","Wallet")
	driver_level=_stat_value(stats,"DRIVER LEVEL","DriverLevel")
	count_label=Label.new()
	count_label.name="VehicleCount"
	count_label.add_theme_font_size_override("font_size",14)
	count_label.add_theme_color_override("font_color",RacingStyle.MUTED)
	count_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	count_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	count_label.clip_text=true
	count_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	finance.add_child(count_label)

	search = LineEdit.new()
	search.placeholder_text = "Search make, model, year or tag…"
	search.tooltip_text="Combine filters, e.g. Ford truck or unowned AWD class:B <50000. Class uses stock rating."
	search.custom_minimum_size.y = 42
	RacingStyle.field(search)
	search.text_changed.connect(_filter)
	vertical.add_child(search)
	vehicle_filters=Filters.new()
	vehicle_filters.configure(search,"dealer")
	vehicle_filters.changed.connect(func():_filter(search.text))
	vertical.add_child(vehicle_filters)
	feedback = Label.new()
	feedback.name = "PurchaseFeedback"
	feedback.text = "Select a vehicle to purchase."
	feedback.add_theme_font_size_override("font_size",13)
	feedback.clip_text=true
	feedback.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	feedback.add_theme_color_override("font_color",RacingStyle.MUTED)
	vertical.add_child(feedback)
	gallery=HBoxContainer.new()
	gallery.size_flags_vertical=Control.SIZE_EXPAND_FILL
	gallery.add_theme_constant_override("separation",14)
	vertical.add_child(gallery)
	spotlight=RacingStyle.vehicle_spotlight(gallery,"SHOWROOM FOCUS")
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	gallery.add_child(scroll)
	grid = GridContainer.new()
	grid.name = "StockGrid"
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",12)
	grid.add_theme_constant_override("v_separation",12)
	scroll.add_child(grid)
	overlay.visible = false
	get_node("/root/MenuNavigation").register_scope(overlay,18,close_menu)
	if is_instance_valid(economy):
		economy.changed.connect(_refresh_cards)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_update_access()


func _stat_value(parent: HBoxContainer, caption: String, node_name: String) -> Label:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",2)
	parent.add_child(column)
	var title := Label.new()
	title.text=caption
	title.add_theme_font_size_override("font_size",12)
	title.add_theme_color_override("font_color",RacingStyle.MUTED)
	column.add_child(title)
	var value := Label.new()
	value.name=node_name
	value.add_theme_font_size_override("font_size",26)
	value.add_theme_color_override("font_color",RacingStyle.ACCENT)
	column.add_child(value)
	return value

static func stock_columns(viewport_width: float) -> int:
	var available := maxf(1.0,viewport_width-SAFE_MARGIN*2.0-SCROLL_RESERVE)
	return maxi(1,floori((available+GRID_GAP)/(CARD_WIDTH+GRID_GAP)))

func _layout() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var pixels:=Vector2(get_window().size)
	var wide:=viewport.x>=1200.0 and viewport.y>=680.0 and pixels.x>=1200.0 and pixels.y>=680.0
	var panel: PanelContainer=spotlight.panel
	var was_wide:=panel.visible
	panel.visible=wide
	if is_instance_valid(main_column):main_column.add_theme_constant_override("separation",12 if wide else 8)
	var rail_width:=panel.get_combined_minimum_size().x+14.0 if wide else 0.0
	var available := maxf(1.0,viewport.x-rail_width-SAFE_MARGIN*2.0-SCROLL_RESERVE)
	var target_width:=CARD_WIDTH/maxf(.66,minf(1.0,pixels.x/maxf(1.0,viewport.x)))
	grid.columns=maxi(1,floori((available+GRID_GAP)/(target_width+GRID_GAP)))
	for item in cards:
		var stock_panel: Control=item.panel
		stock_panel.custom_minimum_size.x=minf(target_width,available)
		(item.picture as TextureRect).custom_minimum_size.y=100.0 if wide else 76.0
		item.performance.set_readable_scale(clampf(viewport.x/maxf(1.0,pixels.x),1.0,1.30))
	launch_button.position = Vector2(minf(410.0,maxf(12.0,viewport.x-360.0)),72.0)
	if wide and not was_wide and overlay.visible:_filter(search.text)


func _update_access() -> void:
	if overlay == null or overlay.visible or not is_instance_valid(manager):
		return
	var site: Dictionary = manager.nearby_shop()
	var prompt_text: String = manager.parking_prompt()
	launch_button.visible = not site.is_empty()
	launch_button.disabled = not manager.can_browse(site)
	if not prompt_text.is_empty():
		launch_button.text = prompt_text


func open_menu() -> void:
	if overlay.visible or get_tree().paused or not is_instance_valid(manager):
		return
	var site: Dictionary = manager.nearby_shop()
	if not manager.can_browse(site):
		return
	_marker_access=Callable()
	_marker_shop=false
	_show_shop(site)

## Marker-only showrooms retain the same cards, prices, levels, purchases,
## and ownership save; their access is rechecked by the marker controller.
func open_marker_menu(site: Dictionary,access: Callable) -> void:
	if overlay.visible or get_tree().paused or not access.is_valid() or not bool(access.call()):return
	_marker_access=access
	_marker_shop=true
	_show_shop(site)

func _show_shop(site: Dictionary) -> void:
	_active_shop = site
	heading.text = str(site.name).to_upper()
	heading.tooltip_text=heading.text
	tier_label.text="CLASS  /  "+str(site.tier).to_upper()
	feedback.text = "Select a vehicle to purchase."
	feedback.tooltip_text=feedback.text
	_paused_here = true
	get_tree().paused = true
	overlay.visible = true
	launch_button.visible = false
	_rebuild_cards()
	vehicle_filters.reset()
	_refresh_cards()
	if not cards.is_empty():_preview_stock(cards[0].entry)
	_last_thumbnail_scroll=scroll.scroll_vertical
	_thumbnail_scroll_cooldown=0.0
	search.grab_focus()


func close_menu() -> void:
	if not overlay.visible:
		return
	overlay.visible = false
	_active_shop = {}
	_marker_access=Callable()
	_marker_shop=false
	get_viewport().gui_release_focus()
	if _paused_here:
		get_tree().paused = false
	_paused_here = false
	_update_access()


## Dealerships list their own vehicles from the cheapest to the most
## expensive. Equal prices use a consistent name/ID tie-breaker.
static func _stock_price_less(a: Dictionary, b: Dictionary) -> bool:
	var price_a := int(a.get("price_usd", 0))
	var price_b := int(b.get("price_usd", 0))
	if price_a != price_b:
		return price_a < price_b
	var name_a := str(a.get("display_name", "")).to_lower()
	var name_b := str(b.get("display_name", "")).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return str(a.get("id", "")) < str(b.get("id", ""))


func _rebuild_cards() -> void:
	var stock: Array[Dictionary] = DealerConfig.available_inventory(_active_shop)
	stock.sort_custom(_stock_price_less)
	var identity:Array[String]=[]
	for entry in stock:identity.append(str(entry.id))
	# Same immutable roster: retain existing controls, art and keyboard focus
	# targets. Purchases/level/wallet remain live in _refresh_cards below.
	if identity==_rendered_stock:
		_filter(search.text)
		return
	_rendered_stock=identity
	for item in cards:
		var previous_panel: Control = item.panel
		# Remove immediately so a close/reopen in one frame cannot leave
		# queued-for-deletion cards ahead of the new price-sorted stock.
		if previous_panel.get_parent() == grid:
			grid.remove_child(previous_panel)
		previous_panel.queue_free()
	cards.clear()
	for entry in stock:
		_add_card(entry)
	vehicle_filters.set_catalog(stock)
	_layout()
	_filter(search.text)


func _add_card(entry: Dictionary) -> void:
	var panel := PanelContainer.new()
	panel.name = "Stock_" + str(entry.id).replace("-","_")
	panel.custom_minimum_size = Vector2(CARD_WIDTH,454)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := RacingStyle.surface(RacingStyle.PANEL,RacingStyle.EDGE,6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel",style)

	grid.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",4)
	panel.add_child(column)
	var picture := TextureRect.new()
	picture.name = "VehiclePhoto"
	picture.custom_minimum_size.y = 100
	picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(picture)
	var name := Label.new()
	name.text = str(entry.display_name)
	name.add_theme_font_size_override("font_size",17)
	name.clip_text = true
	name.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	name.add_theme_color_override("font_color",RacingStyle.TEXT)
	column.add_child(name)
	column.add_child(Filters.tag_row(entry))
	var reference := Label.new()
	reference.name = "ReferenceTrim"
	reference.text = Catalog.reference_label(entry)
	reference.add_theme_font_size_override("font_size",11)
	reference.add_theme_color_override("font_color",RacingStyle.MUTED)
	reference.clip_text = true
	column.add_child(reference)
	var specs := Label.new()
	specs.text = "%s  /  %s  /  HEALTH %d"%[str(entry.drivetrain),str(entry.reference_transmission),int(entry.get("max_health_points",2000))]
	specs.text += "\n" + Catalog.capacity_label(entry)
	specs.add_theme_font_size_override("font_size",12)
	specs.add_theme_color_override("font_color",RacingStyle.TEXT)
	# Unwrapped transmission/trim strings previously inflated every grid column.
	specs.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	specs.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	column.add_child(specs)
	var ratings=StatPanel.new()
	ratings.configure(true,true)
	ratings.show_stats(PerformanceStats.stock(entry),"STOCK")
	column.add_child(ratings)
	var price := Label.new()
	price.name = "PurchasePrice"
	price.text = OwnershipModel.dollars(int(entry.price_usd))
	price.add_theme_font_size_override("font_size",19)
	price.add_theme_color_override("font_color",RacingStyle.ACCENT)
	column.add_child(price)
	var price_basis := Label.new()
	price_basis.name = "PriceBasis"
	price_basis.text = "REF. " + Catalog.price_basis_label(entry)
	price_basis.add_theme_font_size_override("font_size",11)
	price_basis.add_theme_color_override("font_color",RacingStyle.MUTED)
	price_basis.clip_text=true
	column.add_child(price_basis)
	var requirement := Label.new()
	requirement.name = "RequiredLevel"
	requirement.text = "DRIVER LV %d REQUIRED" % int(entry.get("required_player_level",1))
	requirement.add_theme_font_size_override("font_size",12)
	requirement.add_theme_color_override("font_color",RacingStyle.MUTED)
	column.add_child(requirement)
	var action := Button.new()
	action.name = "Buy_" + str(entry.id).replace("-","_")
	action.custom_minimum_size.y = 36
	action.text="BUY"
	RacingStyle.button(action,true,14)
	action.pressed.connect(_purchase.bind(str(entry.id)))
	panel.mouse_entered.connect(_preview_stock.bind(entry))
	action.focus_entered.connect(_preview_stock.bind(entry))
	column.add_child(action)
	panel.tooltip_text = "%s\n%s\n%s" % [
		Catalog.reference_label(entry),
		str(entry.get("reference_price_note","")),
		"Factory source: "+str(entry.get("source_spec_url","")) if
			not str(entry.get("source_spec_url","")).is_empty() else
			"Representative trim figures pending individual source check"]
	panel.tooltip_text += "\nTags: " + " · ".join(SelectionMeta.tags(entry))
	panel.tooltip_text += "\nReference value: " + OwnershipModel.dollars(int(entry.reference_price_usd)) + "\nGame purchase price: " + OwnershipModel.dollars(int(entry.price_usd))
	if not str(entry.get("source_price_url","")).is_empty():
		panel.tooltip_text += "\nPricing reference: " + str(entry.source_price_url)
	if bool(entry.source_model_unverified):
		panel.tooltip_text += "\nArtwork association remains provisional"
	var rating:=SelectionMeta.stock_rating(entry)
	var class_label:=Label.new()
	class_label.name="PerformanceClass"
	class_label.add_theme_font_size_override("font_size",12)
	class_label.add_theme_color_override("font_color",RacingStyle.TEXT)
	class_label.text="STOCK %s %d  ·  %s"%[rating["class"],rating.score,entry.drivetrain]
	column.add_child(class_label)
	column.move_child(class_label,action.get_index())
	cards.append({"performance":ratings,"stock":rating,"class_label":class_label,"panel":panel,"picture":picture,"entry":entry,"action":action})


func _refresh_cards() -> void:
	if not is_instance_valid(economy) or wallet == null or not overlay.visible:
		return
	wallet.text=OwnershipModel.dollars(economy.balance)
	driver_level.text="%d / 100" % economy.player_level()
	for item in cards:
		var entry: Dictionary = item.entry
		var action: Button = item.action
		if not economy.owns(str(entry.id)):
			item.class_label.text="STOCK %s %d  ·  %s"%[item.stock["class"],item.stock.score,entry.drivetrain]
		if economy.owns(str(entry.id)):
			var current:=Catalog.make_configuration(entry)
			economy.apply_car_upgrades(current,entry.id)
			var tuned:=preload("res://scripts/vehicle/upgrade_parts.gd").rating(current)
			item.class_label.text="STOCK %s %d  ·  TUNED %s %d"%[item.stock["class"],item.stock.score,tuned["class"],tuned.score]
			action.text = "OWNED  /  IN GARAGE"
			action.disabled = true
		elif not economy.can_buy_at_level(entry):
			action.text = "LOCKED  /  DRIVER LV %d" % economy.required_player_level(entry)
			action.disabled = true
		elif economy.can_afford(entry):
			action.text = "BUY  " + OwnershipModel.dollars(int(entry.price_usd))
			action.disabled = false
		else:
			action.text = "INSUFFICIENT FUNDS"
			action.disabled = true
	if overlay.visible:_filter(search.text)


func _preview_stock(entry: Dictionary) -> void:
	if spotlight.is_empty() or not spotlight.panel.visible or entry.is_empty():return
	var note:=OwnershipModel.dollars(int(entry.price_usd))+"  /  DRIVER LV %d"%int(entry.get("required_player_level",1))
	if is_instance_valid(economy) and economy.owns(str(entry.id)):note="OWNED  /  STOCK COMPARISON; FITTED STATS IN GARAGE"
	RacingStyle.show_vehicle(spotlight,entry,null,note)

func _purchase(id: String) -> void:
	if _active_shop.is_empty():return
	if _marker_shop:
		if not _marker_access.is_valid() or not bool(_marker_access.call()):return
	elif not is_instance_valid(manager) or not manager.can_browse(_active_shop):return
	var entry := Catalog.find_by_id(id)
	if entry.is_empty() or not DealerConfig.sells(_active_shop,id):
		return
	var result := economy.purchase(id)
	match result:
		"purchased":
			feedback.text = "PURCHASED: %s. Equip at an owned garage (Map > Garages)." % str(entry.display_name)
		"insufficient":
			feedback.text = "Not enough funds for " + str(entry.display_name)
		"level_locked":
			feedback.text = "Requires driver level %d to buy %s." % [
				economy.required_player_level(entry),str(entry.display_name)]
		"owned":
			feedback.text = "Already owned."
		_:
			feedback.text = "Unable to complete purchase: " + result
	feedback.tooltip_text=feedback.text
	_refresh_cards()


func _filter(query: String) -> void:
	var chosen:Dictionary=vehicle_filters.values() if is_instance_valid(vehicle_filters) else {}
	var shown:=0
	var first:Dictionary={}
	var preview_visible:=false
	for item in cards:
		var entry:Dictionary=item.entry
		var owned:=economy.owns(str(entry.id)) if is_instance_valid(economy) else false
		var can_buy:bool=is_instance_valid(economy) and not owned and economy.can_buy_at_level(entry) and economy.can_afford(entry)
		var matches:=SelectionMeta.matches(entry,str(item.stock["class"]),query,chosen,owned,can_buy)
		(item.panel as Control).visible=matches
		if matches:
			shown+=1
			if first.is_empty():first=entry
			if str(spotlight.get("id",""))==str(entry.id):preview_visible=true
	count_label.text="%d / %d VEHICLES  /  %s"%[shown,cards.size(),str(_active_shop.get("region",""))] if shown>0 else "NO MATCHES  /  CLEAR FILTERS"
	scroll.scroll_vertical=0
	if not spotlight.is_empty() and spotlight.panel.visible and not preview_visible:
		if first.is_empty():RacingStyle.show_vehicle(spotlight,{},null,"No matches. Clear filters.")
		else:_preview_stock(first)
	_clock=1.0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (not event.pressed or event.echo):return
	if event.is_action_pressed("interact"):
		# Let the Ashford staging area handle F when no dealership is near.
		if overlay.visible:
			close_menu()
			get_viewport().set_input_as_handled()
		elif is_instance_valid(manager) and manager.can_browse(manager.nearby_shop()):
			open_menu()
			get_viewport().set_input_as_handled()
	elif overlay.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		close_menu()
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	_clock += dt
	if not overlay.visible:
		if _clock >= 0.13:
			_clock = 0.0
			_update_access()
		return
	var offset:=scroll.scroll_vertical
	if offset!=_last_thumbnail_scroll:
		_last_thumbnail_scroll=offset
		_thumbnail_scroll_cooldown=.10
	else:_thumbnail_scroll_cooldown=maxf(0.0,_thumbnail_scroll_cooldown-dt)
	if _clock < 0.1:
		return
	_clock = 0.0
	var viewport_rect := scroll.get_global_rect().grow(160.0)
	var created:=false
	var pending:=false
	for item in cards:
		var panel: Control = item.panel
		var picture: TextureRect = item.picture
		if not panel.visible or not viewport_rect.intersects(panel.get_global_rect()):
			picture.texture = null
			continue
		if picture.texture != null:
			continue
		var path := str((item.entry as Dictionary).texture)
		if not _thumb_cache.has(path):
			if created:
				pending=true
				continue
			var thumbnail:=VehicleThumbnail.texture(path,Vector2(235,124))
			if thumbnail==null:continue
			created=true
			_thumb_cache[path]=thumbnail
		picture.texture = _thumb_cache[path]
	# Continue on the next rendered frame while new visible art is pending.
	# Cached textures can be reassigned immediately without a readback.
	# During rapid scrolling service at most one new readback per ~50ms,
	# giving cheap frames space; immediately complete visible cards at rest.
	if pending:_clock=.05 if _thumbnail_scroll_cooldown>0.0 else 1.0
