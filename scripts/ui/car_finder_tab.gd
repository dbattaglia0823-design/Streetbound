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
var inventory
var dashboard:Node
var route_action:Callable
var search:LineEdit
var filters:HBoxContainer
var count:Label
var empty:Label
var scroller:ScrollContainer
var list:VBoxContainer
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
	list.add_theme_constant_override("separation",8);scroller.add_child(list)
	load_more=Button.new();load_more.name="CarFinderLoadMore";load_more.custom_minimum_size.y=42
	RacingStyle.button(load_more,false,15);load_more.pressed.connect(append_batch);list.add_child(load_more)
	search.text_changed.connect(func(_value):
		if not _building:refresh(false))
	filters.changed.connect(func():
		if not _building:refresh(false))
	_built=true

func _label(text:String,font_size:int,tint:Color)->Label:
	var l:=Label.new();l.text=text;l.add_theme_font_size_override("font_size",font_size)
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
		list.remove_child(row);row.queue_free()
	rows.clear();filtered.clear()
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
	for i in range(start,end):_add_row(filtered[i])
	list.move_child(load_more,list.get_child_count()-1)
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
	RacingStyle.button(button,false,15);list.add_child(button)
	button.disabled=site.is_empty() or not route_action.is_valid()
	button.pressed.connect(func():route_action.call(str(entry.id)))
	var content:=MarginContainer.new();content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:content.add_theme_constant_override("margin_"+side,10)
	content.mouse_filter=Control.MOUSE_FILTER_IGNORE;button.add_child(content)
	var row:=HBoxContainer.new();row.add_theme_constant_override("separation",14);row.mouse_filter=Control.MOUSE_FILTER_IGNORE;content.add_child(row)
	var photo:=TextureRect.new();photo.name="CarPreview";photo.custom_minimum_size=Vector2(110,90)
	photo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;photo.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(photo)
	var details:=VBoxContainer.new();details.size_flags_horizontal=Control.SIZE_EXPAND_FILL;details.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(details)
	var name_label:=_label(str(entry.display_name),19,RacingStyle.TEXT);name_label.name="CarName";details.add_child(name_label)
	details.add_child(Filters.tag_row(entry))
	var data:Dictionary=PerformanceStats.stock(entry)
	var specs:=_label("%.0f HP  ·  %.0f Nm  ·  %.0f kg  ·  %.2f μ"%[data.power_hp,data.torque_nm,data.mass_kg,data.tire_grip],13,RacingStyle.MUTED)
	specs.name="CarSpecs";details.add_child(specs)
	var ratings:=_label(PerformanceStats.summary(data),12,RacingStyle.TEXT);ratings.name="CarRatings"
	ratings.tooltip_text="Stock ratings 1–10  /  "+PerformanceStats.EXPLAIN;details.add_child(ratings)
	var dealer:=_label(str(site.get("name","Dealership unavailable")),14,RacingStyle.NITROUS if not site.is_empty() else RacingStyle.MUTED)
	dealer.name="CarDealer";details.add_child(dealer)
	var summary:=VBoxContainer.new();summary.custom_minimum_size.x=180;summary.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(summary)
	for spec in [[Ownership.dollars(int(entry.price_usd)),22,RacingStyle.ACCENT,"CarPrice"],
		[state,13,RacingStyle.MUTED,"CarStatus"],
		["%s · CLASS %s · H %d"%[str(entry.get("drivetrain","—")),Metadata.stock_class(entry),int(entry.get("max_health_points",2000))],12,RacingStyle.MUTED,"CarTypeHealth"],
		["SET GPS TO DEALER" if not button.disabled else "NO DEALER FOUND",13,RacingStyle.NITROUS if not button.disabled else RacingStyle.MUTED,"CarAction"]]:
		var label:=_label(spec[0],spec[1],spec[2]);label.name=spec[3];label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT;summary.add_child(label)
	button.custom_minimum_size.y=maxf(136.0,content.get_combined_minimum_size().y)
	button.tooltip_text=("Route to %s to find %s"%[str(site.get("name","")),str(entry.display_name)] if not button.disabled else "No active dealership location for this car")+"\n"+" · ".join(Metadata.tags(entry))+"\n"+PerformanceStats.numbers(data)+"\n"+PerformanceStats.EXPLAIN
	rows.append({"row":button,"entry":entry,"site":site,"photo":photo})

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
			var texture:=Thumbnail.texture(path,Vector2(110,90),4)
			if texture==null:continue
			_thumbs[path]=texture
		photo.texture=_thumbs[path]
