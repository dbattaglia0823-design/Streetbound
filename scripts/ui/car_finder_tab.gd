extends VBoxContainer
## Read-only catalogue tab for the unified Cars screen. Uses the same live
## price order, stock stats, eligibility and dealership sites as the pause hub.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Metadata=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const PerformanceStats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const Filters=preload("res://scripts/ui/vehicle_selection_filters.gd")
const RacingStyle=preload("res://scripts/ui/racing_menu_style.gd")
const Thumbnail=preload("res://scripts/ui/vehicle_thumbnail.gd")
const BATCH:=18
const CARD_MIN_WIDTH:=270.0
const GRID_GAP:=10
const CARD_PHOTO_SIZE:=Vector2(84,90)
var inventory
var dashboard:Node
var route_action:Callable
var search:LineEdit
var filters:HBoxContainer
var count:Label
var empty:Label
var scroller:ScrollContainer
var list:VBoxContainer
var grid:GridContainer
var _fillers:Array[Control]=[]
var _card_scale:=1.0
var load_more:Button
var filtered:Array[Dictionary]=[]
var rows:Array[Dictionary]=[]
var _thumbs:Dictionary={}
var _last_scroll:=-1
var _last_area:=Rect2()
var _thumb_dirty:=true
var _generation:=0
var _built:=false
var _building:=false

func configure(ownership,dash:Node,on_route:Callable)->void:
	name="FindCarsTab";size_flags_vertical=Control.SIZE_EXPAND_FILL
	size_flags_horizontal=Control.SIZE_EXPAND_FILL
	inventory=ownership;dashboard=dash;route_action=on_route
	add_theme_constant_override("separation",8)
	var hint:=_label("Stock ratings 1–10. Find a car and set GPS to its real dealership; purchases are made at the dealership.",14,RacingStyle.MUTED)
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;add_child(hint)
	var header:=HBoxContainer.new();add_child(header)
	search=LineEdit.new();search.name="CarFinderSearch"
	search.placeholder_text="Search car, dealer, year or tag…"
	search.size_flags_horizontal=Control.SIZE_EXPAND_FILL;search.custom_minimum_size.y=39
	RacingStyle.field(search);header.add_child(search)
	count=_label("",13,RacingStyle.ACCENT);count.name="CarFinderCount";count.custom_minimum_size.x=135;count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT;header.add_child(count)
	filters=Filters.new();filters.configure(search,"catalog");add_child(filters)
	empty=_label("No matching cars. Clear search and filters to see the catalogue.",15,RacingStyle.MUTED);empty.name="CarFinderEmpty";add_child(empty);empty.hide()
	scroller=ScrollContainer.new();scroller.name="CarFinderScroll"
	scroller.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroller.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;scroller.follow_focus=true;add_child(scroller)
	list=VBoxContainer.new();list.name="CarFinderRows";list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",10);scroller.add_child(list)
	grid=GridContainer.new();grid.name="CarFinderGrid";grid.columns=3
	grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",GRID_GAP)
	grid.add_theme_constant_override("v_separation",GRID_GAP)
	list.add_child(grid)
	scroller.resized.connect(_layout_cards)
	get_viewport().size_changed.connect(_layout_cards)
	load_more=Button.new();load_more.name="CarFinderLoadMore";load_more.custom_minimum_size.y=42
	RacingStyle.button(load_more,false,15);load_more.pressed.connect(append_batch);list.add_child(load_more)
	search.text_changed.connect(func(_value):
		if not _building:refresh(false))
	filters.changed.connect(func():
		if not _building:refresh(false))
	_built=true

func _label(text:String,font_size:int,tint:Color)->Label:
	var l:=Label.new();l.text=text;l.add_theme_font_size_override("font_size",font_size)
	l.set_meta("finder_base_font",font_size)
	l.add_theme_color_override("font_color",tint);l.clip_text=true
	l.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return l

func _catalog()->Array[Dictionary]:
	if is_instance_valid(dashboard) and dashboard.has_method("_sorted_cars"):return dashboard._sorted_cars()
	var entries:Array[Dictionary]=[]
	entries.assign(Catalog.all())
	entries.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return int(a.price_usd)<int(b.price_usd) if int(a.price_usd)!=int(b.price_usd) else str(a.display_name)<str(b.display_name))
	return entries

func _site(entry:Dictionary)->Dictionary:
	return dashboard._car_dealership_site(entry) if is_instance_valid(dashboard) and dashboard.has_method("_car_dealership_site") else {}

func reset_search()->void:
	if not _built:return
	_building=true;filters.reset();_building=false
	refresh(false)

func refresh(keep_scroll:bool=true)->void:
	if not _built:return
	var old_scroll:int=scroller.scroll_vertical if keep_scroll else 0
	var old_count:int=rows.size() if keep_scroll else 0
	_generation+=1;var generation:=_generation
	_building=true;filters.set_catalog(Catalog.all());_building=false
	var chosen:Dictionary=filters.values()
	for item in rows:
		var row:Button=item.row
		grid.remove_child(row);row.queue_free()
	rows.clear();filtered.clear();_clear_fillers()
	var needs_class:=Metadata.requires_class(search.text,chosen)
	for entry in _catalog():
		var owned:bool=is_instance_valid(inventory) and inventory.owns(str(entry.id))
		var eligible:bool=is_instance_valid(inventory) and not owned and inventory.can_buy_at_level(entry) and inventory.can_afford(entry)
		var site:=_site(entry)
		if Metadata.matches(entry,Metadata.stock_class(entry) if needs_class else "",search.text,chosen,owned,eligible,str(site.get("name",""))):
			filtered.append(entry)
	count.text="%d / %d CARS"%[filtered.size(),Catalog.all().size()]
	empty.visible=filtered.is_empty();append_batch()
	while rows.size()<mini(old_count,filtered.size()):append_batch()
	scroller.scroll_vertical=0
	if old_scroll>0:
		_restore_scroll.call_deferred(old_scroll,generation)

func _restore_scroll(value:int,generation:int)->void:
	await get_tree().process_frame
	if generation==_generation and is_instance_valid(scroller):scroller.scroll_vertical=value

func append_batch()->void:
	var start:=rows.size()
	var end:=mini(start+BATCH,filtered.size())
	_clear_fillers()
	for i in range(start,end):_add_row(filtered[i])
	_layout_cards();_fill_grid()
	load_more.visible=end<filtered.size()
	load_more.text="SHOW MORE CARS  /  %d REMAINING"%(filtered.size()-end)
	_thumb_dirty=true

func _add_row(entry:Dictionary)->void:
	var site:=_site(entry)
	var owned:bool=is_instance_valid(inventory) and inventory.owns(str(entry.id))
	var state:="AVAILABLE"
	if owned:state="OWNED"
	elif is_instance_valid(inventory) and not inventory.can_buy_at_level(entry):state="UNLOCK AT LV %d"%inventory.required_player_level(entry)
	elif is_instance_valid(inventory) and not inventory.can_afford(entry):state="SAVE UP TO BUY"
	var button:=Button.new();button.name="FinderCar_"+str(entry.id).replace("-","_")
	button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	RacingStyle.button(button,false,15);grid.add_child(button)
	button.disabled=site.is_empty() or not route_action.is_valid()
	button.pressed.connect(func():route_action.call(str(entry.id)))
	var content:=MarginContainer.new();content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:content.add_theme_constant_override("margin_"+side,10)
	content.mouse_filter=Control.MOUSE_FILTER_IGNORE;button.add_child(content)
	var body:=VBoxContainer.new();body.add_theme_constant_override("separation",4);body.mouse_filter=Control.MOUSE_FILTER_IGNORE;content.add_child(body)
	var row:=HBoxContainer.new();row.add_theme_constant_override("separation",10);row.mouse_filter=Control.MOUSE_FILTER_IGNORE;body.add_child(row)
	var photo:=TextureRect.new();photo.name="CarPreview";photo.custom_minimum_size=CARD_PHOTO_SIZE
	photo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;photo.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(photo)
	var details:=VBoxContainer.new();details.size_flags_horizontal=Control.SIZE_EXPAND_FILL;details.mouse_filter=Control.MOUSE_FILTER_IGNORE;details.add_theme_constant_override("separation",2);row.add_child(details)
	var name_label:=_label(str(entry.display_name),18,RacingStyle.TEXT);name_label.name="CarName";details.add_child(name_label)
	var tag:=_label(" · ".join(Metadata.primary_tags(entry)),13,RacingStyle.MUTED);tag.tooltip_text=" · ".join(Metadata.tags(entry));details.add_child(tag)
	var price:=_label(Ownership.dollars(int(entry.price_usd)),23,RacingStyle.ACCENT);price.name="CarPrice";details.add_child(price)
	var status:=_label(state,13,RacingStyle.POSITIVE if owned else RacingStyle.MUTED);status.name="CarStatus";details.add_child(status)
	var data:Dictionary=PerformanceStats.stock(entry)
	var metrics:=HBoxContainer.new();metrics.mouse_filter=Control.MOUSE_FILTER_IGNORE;metrics.add_theme_constant_override("separation",8);body.add_child(metrics)
	var technical:=VBoxContainer.new();technical.size_flags_horizontal=Control.SIZE_EXPAND_FILL;technical.mouse_filter=Control.MOUSE_FILTER_IGNORE;technical.add_theme_constant_override("separation",1);metrics.add_child(technical)
	var specs:=_label("%.0f HP  ·  %.0f Nm\n%.0f kg  ·  %.2f μ"%[data.power_hp,data.torque_nm,data.mass_kg,data.tire_grip],13,RacingStyle.MUTED)
	specs.name="CarSpecs";technical.add_child(specs)
	var type_health:=_label("%s · CLASS %s · H %d"%[str(entry.get("drivetrain","—")),Metadata.stock_class(entry),int(entry.get("max_health_points",2000))],13,RacingStyle.MUTED);type_health.name="CarTypeHealth";technical.add_child(type_health)
	var r:Dictionary=data.ratings
	var ratings:=_label("SPD %.1f  ·  ACC %.1f  ·  GRIP %.1f\nWT↑ %.1f  ·  OFF %.1f  ·  DRFT %.1f"%[r.speed,r.acceleration,r.grip,r.weight,r.offroad,r.drift],13,RacingStyle.TEXT);ratings.name="CarRatings"
	ratings.tooltip_text="Stock ratings 1–10  /  "+PerformanceStats.EXPLAIN;ratings.size_flags_horizontal=Control.SIZE_EXPAND_FILL;ratings.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;metrics.add_child(ratings)
	var rule:=ColorRect.new();rule.color=RacingStyle.EDGE;rule.custom_minimum_size.y=1;rule.mouse_filter=Control.MOUSE_FILTER_IGNORE;body.add_child(rule)
	var footer:=HBoxContainer.new();footer.mouse_filter=Control.MOUSE_FILTER_IGNORE;footer.add_theme_constant_override("separation",8);body.add_child(footer)
	var dealer:=_label(str(site.get("name","Dealership unavailable")),14,RacingStyle.TEXT if not site.is_empty() else RacingStyle.MUTED)
	dealer.name="CarDealer";dealer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer.add_child(dealer)
	var action:=_label("SET GPS TO DEALER  →" if not button.disabled else "NO DEALER FOUND",14,RacingStyle.NITROUS if not button.disabled else RacingStyle.MUTED)
	action.name="CarAction";action.size_flags_horizontal=Control.SIZE_EXPAND_FILL;action.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT;footer.add_child(action)
	button.tooltip_text=("Route to %s to find %s"%[str(site.get("name","")),str(entry.display_name)] if not button.disabled else "No active dealership location for this car")+"\n"+" · ".join(Metadata.tags(entry))+"\n"+PerformanceStats.numbers(data)+"\n"+PerformanceStats.EXPLAIN
	var item:Dictionary={"row":button,"entry":entry,"site":site,"photo":photo,"content":content}
	rows.append(item)
	_resize_card(item)

# Fit real available width and readable physical card widths independently.
# The root canvas stays ~1440 logical pixels even on smaller windows.
func _layout_cards()->void:
	if not is_instance_valid(grid) or scroller.size.x<=0.0:return
	var width:=maxf(1.0,scroller.size.x-18.0)
	var scale_x:=minf(1.0,float(get_window().size.x)/maxf(1.0,get_viewport_rect().size.x))
	var columns:=clampi(floori((width+GRID_GAP)/(CARD_MIN_WIDTH+GRID_GAP)),1,3)
	columns=mini(columns,clampi(floori((width*scale_x+GRID_GAP*scale_x)/(CARD_MIN_WIDTH*0.9+GRID_GAP*scale_x)),1,3))
	var card_scale:=clampf(0.66/maxf(scale_x,0.01),1.0,2.1)
	if not is_equal_approx(_card_scale,card_scale):
		_card_scale=card_scale
		for item in rows:_resize_card(item)
	if grid.columns==columns:return
	grid.columns=columns
	_fill_grid()
	_thumb_dirty=true

func _resize_card(item:Dictionary)->void:
	var button:Button=item.row
	var content:MarginContainer=item.content
	var photo:TextureRect=item.photo
	photo.custom_minimum_size=CARD_PHOTO_SIZE*_card_scale
	for label in content.find_children("*","Label",true,false):
		label.add_theme_font_size_override("font_size",roundi(float(label.get_meta("finder_base_font",13))*_card_scale))
	button.custom_minimum_size.y=maxf(208.0*_card_scale,content.get_combined_minimum_size().y)

func _clear_fillers()->void:
	for filler in _fillers:
		grid.remove_child(filler);filler.queue_free()
	_fillers.clear()

func _fill_grid()->void:
	_clear_fillers()
	if rows.is_empty():return
	# Keep the same card width for one/few filtered results; no fake clickable
	# entries. Empty slots have no paint, focus, tooltip or mouse input.
	var missing:=(grid.columns-rows.size()%grid.columns)%grid.columns
	for i in missing:
		var filler:=Control.new();filler.mouse_filter=Control.MOUSE_FILTER_IGNORE;filler.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		grid.add_child(filler);_fillers.append(filler)

func _process(_dt:float)->void:
	if not _built or not is_visible_in_tree():return
	if load_more.visible:
		var bar:=scroller.get_v_scroll_bar()
		if bar.page>0.0 and bar.max_value>bar.page and bar.value+bar.page>=bar.max_value-100.0:append_batch()
	var area:=scroller.get_global_rect().grow(45.0)
	var offset:=scroller.scroll_vertical
	if not _thumb_dirty and area==_last_area and offset==_last_scroll:return
	_last_area=area;_last_scroll=offset;_thumb_dirty=false
	var created:=false
	for item in rows:
		var photo:TextureRect=item.photo
		if not area.intersects(item.row.get_global_rect()):
			photo.texture=null;continue
		if photo.texture!=null:continue
		var path:=str(item.entry.get("texture",""))
		if path.is_empty() or not ResourceLoader.exists(path,"Texture2D"):continue
		if not _thumbs.has(path):
			if created:_thumb_dirty=true;continue
			created=true
			var texture:=Thumbnail.texture(path,CARD_PHOTO_SIZE,4)
			if texture==null:continue
			_thumbs[path]=texture
		photo.texture=_thumbs[path]
