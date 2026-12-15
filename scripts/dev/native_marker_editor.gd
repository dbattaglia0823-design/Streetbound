extends RefCounted
## Editor-specific, undoable marker configuration. Game play uses the same
## authored ID links, not approximated marker/category labels.
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const ContactEditor=preload("res://scripts/dev/native_contract_contact_editor.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const DealerConfig=preload("res://scripts/world/dealership_config.gd")
var dialog: AcceptDialog
var marker_id: String=""
var name_input: LineEdit
var description_input: LineEdit
var type_input: OptionButton
var enabled_input: CheckBox
var radius_input: SpinBox
var area_shape_input: OptionButton
var area_help: Label
var quick_area_panel: VBoxContainer
var quick_shape: OptionButton
var quick_size: SpinBox
var quick_hint: Label
var quick_syncing:=false
var layer_input: SpinBox
var weight_input: SpinBox
var race_input: OptionButton
var required_input: OptionButton
var dealer_input: OptionButton
var contact_editor=ContactEditor.new()
var contract_fields: VBoxContainer
var garage_fields: VBoxContainer
var garage_default: CheckBox
var garage_cost: SpinBox
var garage_level: SpinBox
var garage_tier: OptionButton
var contract_kind_input: OptionButton
var contract_destination_input: OptionButton
var feedback: Label
var race_fields: VBoxContainer
var prerequisite_fields: VBoxContainer
var dealer_fields: VBoxContainer
var edit_button: Button
var stock_button: Button
var stock_dialog: ConfirmationDialog
var stock_search: LineEdit
var stock_sort: OptionButton
var stock_class: OptionButton
var stock_list: ItemList
var stock_count: Label
var stock_ids: Dictionary={}
var stock_session: RefCounted
var stock_marker_id: String=""
var stock_revision: int=-1
var stock_syncing:=false

func _text_label(parent: Node,label_text: String) -> void:
	var label:=Label.new()
	label.text=label_text
	parent.add_child(label)

func build(e,panel: Node) -> void:
	_build_quick_area(e,panel)
	edit_button=e._btn("Edit Selected Marker...",panel,func():open_for(e,e.source_id))
	edit_button.tooltip_text="Edit spawn, race/mission links, fast travel, traffic and access conditions."
	dialog=AcceptDialog.new()
	dialog.name="EditMarkerDialog"
	dialog.title="Edit Game Marker"
	dialog.ok_button_text="Cancel"
	dialog.min_size=Vector2i(540,650)
	dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	e.add_child(dialog)
	var scroll:=ScrollContainer.new()
	scroll.custom_minimum_size=Vector2(500,545)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var form:=VBoxContainer.new()
	form.custom_minimum_size.x=485
	form.add_theme_constant_override("separation",8)
	scroll.add_child(form)
	_text_label(form,"MARKER NAME")
	name_input=LineEdit.new()
	name_input.max_length=120
	form.add_child(name_input)
	_text_label(form,"DESCRIPTION / HELP TEXT")
	description_input=LineEdit.new()
	description_input.max_length=500
	description_input.placeholder_text="e.g. Downtown race hub, or a landmark description"
	form.add_child(description_input)
	type_input=e._options(form,"Marker type",Rules.TYPES)
	garage_fields=VBoxContainer.new()
	form.add_child(garage_fields)
	_text_label(garage_fields,"GARAGE OWNERSHIP")
	garage_default=CheckBox.new()
	garage_default.text="Default starter garage (free, level 1)"
	garage_fields.add_child(garage_default)
	garage_cost=e._number(garage_fields,"Purchase cost $ (0 = free)",0,1000000000,25000)
	garage_cost.step=1
	garage_level=e._number(garage_fields,"Required player level",1,100,1)
	garage_level.step=1
	_text_label(garage_fields,"GARAGE TIER")
	garage_tier=e._options(garage_fields,"Tier",Rules.GARAGE_TIERS)
	garage_tier.tooltip_text="Starter / Street / Performance / Underground / Headquarters. Higher tiers discount crew recruitment."
	garage_default.toggled.connect(func(enabled: bool):
		garage_cost.editable=not enabled
		garage_level.editable=not enabled
		if enabled:
			garage_cost.value=0
			garage_level.value=1
			enabled_input.button_pressed=true
			if required_input.item_count>0:required_input.select(0))
	contract_fields=VBoxContainer.new()
	form.add_child(contract_fields)
	_text_label(contract_fields,"DRIVING CONTRACT TYPE")
	contract_kind_input=e._options(contract_fields,"Vehicle-only job",
		["courier","smuggling","getaway"])
	_text_label(contract_fields,"Contract destination marker (place a dropoff first)")
	contract_destination_input=OptionButton.new()
	contract_fields.add_child(contract_destination_input)
	contact_editor.build(form)
	type_input.item_selected.connect(func(_index: int)->void:_refresh_type_fields())
	enabled_input=CheckBox.new()
	enabled_input.text="Enabled in gameplay"
	enabled_input.button_pressed=true
	form.add_child(enabled_input)
	area_shape_input=e._options(form,"Interaction area shape",["circle","square","custom"])
	radius_input=e._number(form,"Interaction size (m: radius / half-width)",4,50,12)
	radius_input.step=1
	area_help=Label.new()
	area_help.text="Custom: save, then drag the highlighted boundary vertices in Select / Edit."
	area_help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	form.add_child(area_help)
	area_shape_input.item_selected.connect(func(_index: int)->void:_refresh_area_fields())
	layer_input=e._number(form,"Objective road layer (6 m)",-2,2,0)
	layer_input.step=1
	weight_input=e._number(form,"Traffic spawn priority (1–10)",1,10,3)
	weight_input.step=1
	race_fields=VBoxContainer.new();form.add_child(race_fields)
	_text_label(race_fields,"Linked race / mission")
	race_input=OptionButton.new();race_fields.add_child(race_input)
	prerequisite_fields=VBoxContainer.new();form.add_child(prerequisite_fields)
	_text_label(prerequisite_fields,"Unlock after event victory (optional)")
	required_input=OptionButton.new();prerequisite_fields.add_child(required_input)
	dealer_fields=VBoxContainer.new();form.add_child(dealer_fields)
	_text_label(dealer_fields,"Linked dealership")
	dealer_input=OptionButton.new();dealer_fields.add_child(dealer_input)
	stock_button=e._btn("Edit Dealership Stock...",dealer_fields,func():_open_stock(e))
	stock_button.tooltip_text="Choose any playable vehicle from the full game catalog."
	_build_stock(e)
	feedback=Label.new()
	feedback.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	feedback.text="Mission markers start their linked race. Fast travel is available between unlocked travel markers while stationary."
	form.add_child(feedback)
	e._btn("Save Marker Settings",form,func():save(e))
	_refresh_type_fields()

func _build_stock(e) -> void:
	stock_dialog=ConfirmationDialog.new()
	stock_dialog.name="DealershipPointStock"
	stock_dialog.title="Dealership stock"
	stock_dialog.ok_button_text="Apply stock"
	stock_dialog.min_size=Vector2i(640,520)
	stock_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	e.add_child(stock_dialog)
	var panel:=VBoxContainer.new();panel.custom_minimum_size=Vector2(590,450);stock_dialog.add_child(panel)
	_text_label(panel,"Select vehicles from the full playable catalog. Ctrl-click to add or remove entries.")
	stock_search=LineEdit.new();stock_search.placeholder_text="Search vehicle name or model ID";panel.add_child(stock_search)
	stock_search.text_changed.connect(func(_text: String):_refresh_stock_list())
	stock_class=Catalog.Classes.filter_option();panel.add_child(stock_class)
	stock_class.item_selected.connect(func(_index: int):_refresh_stock_list())
	stock_sort=OptionButton.new()
	stock_sort.name="StockSort"
	for option in ["A-Z", "Z-A", "Price High", "Price Low"]:stock_sort.add_item(option)
	stock_sort.select(0)
	panel.add_child(stock_sort)
	stock_sort.item_selected.connect(func(_index: int):_refresh_stock_list())
	var buttons:=HBoxContainer.new();panel.add_child(buttons)
	e._btn("Add all visible",buttons,func():
		for i in stock_list.item_count:stock_ids[str(stock_list.get_item_metadata(i))]=true
		_refresh_stock_list())
	e._btn("Remove all visible",buttons,func():
		for i in stock_list.item_count:stock_ids.erase(str(stock_list.get_item_metadata(i)))
		_refresh_stock_list())
	e._btn("Clear stock",buttons,func():stock_ids.clear();_refresh_stock_list())
	var class_actions:=HBoxContainer.new();panel.add_child(class_actions)
	e._btn("Add class",class_actions,func():
		for id in Catalog.ids_in_class(str(stock_class.get_selected_metadata())):stock_ids[id]=true
		_refresh_stock_list())
	e._btn("Remove class",class_actions,func():
		for id in Catalog.ids_in_class(str(stock_class.get_selected_metadata())):stock_ids.erase(id)
		_refresh_stock_list())
	stock_list=ItemList.new();stock_list.select_mode=ItemList.SELECT_MULTI
	stock_list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	panel.add_child(stock_list)
	stock_list.multi_selected.connect(func(_index: int,_chosen: bool):
		if stock_syncing:return
		# Synchronize all visible rows; hidden search results stay selected.
		for i in stock_list.item_count:
			var id:=str(stock_list.get_item_metadata(i))
			if stock_list.is_selected(i):stock_ids[id]=true
			else:stock_ids.erase(id)
		stock_count.text="%d vehicles selected"%stock_ids.size())
	stock_count=Label.new();panel.add_child(stock_count)
	stock_dialog.confirmed.connect(func():_apply_stock(e))
	stock_dialog.canceled.connect(func():
		if e.authoring==stock_session and e.authoring.edit_revision==stock_revision:open_for(e,stock_marker_id))

## Sort a copy: the catalog and selected vehicle IDs remain unchanged.
static func sorted_stock(cars: Array[Dictionary], mode: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = cars.duplicate()
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if mode in [2,3]:
			var pa:=float(a.get("price_usd",0))
			var pb:=float(b.get("price_usd",0))
			if pa!=pb:return pa>pb if mode==2 else pa<pb
		var order:=str(a.get("display_name",a.id)).nocasecmp_to(str(b.get("display_name",b.id)))
		if order!=0:return order>0 if mode==1 else order<0
		return str(a.id)<str(b.id))
	return result

func _refresh_stock_list() -> void:
	if not is_instance_valid(stock_list):return
	stock_syncing=true
	stock_list.clear()
	var query:=stock_search.text.strip_edges().to_lower()
	for car in sorted_stock(Catalog.all(),stock_sort.selected):
		if not Catalog.Classes.matches(car,stock_class):continue
		var id:=str(car.id)
		var caption:=str(car.get("display_name",id))
		if not query.is_empty() and query not in (caption+" "+id).to_lower():continue
		stock_list.add_item("%s  |  $%s"%[Catalog.Classes.caption(car),str(car.get("price_usd",0))])
		stock_list.set_item_metadata(stock_list.item_count-1,id)
		if stock_ids.has(id):stock_list.select(stock_list.item_count-1,false)
	stock_count.text="%d vehicles selected"%stock_ids.size()
	stock_syncing=false

func _open_stock(e) -> void:
	if e._editing_locked() or not e.source_ready:return
	var point: Dictionary=e.authoring.marker_at_id(marker_id)
	var properties: Dictionary=point.get("properties",{})
	var linked:=str(properties.get("dealer_id",""))
	if str(point.get("type",""))!="dealership" or linked!=str(dealer_input.get_selected_metadata()):
		feedback.text="Save the dealership marker type and link first, then reopen Customize Point.";return
	stock_ids.clear()
	if linked.is_empty():
		for id in properties.get("dealer_inventory",[]):stock_ids[str(id)]=true
	else:
		var shop: Dictionary=e.authoring.dealership_at_id(linked)
		if shop.is_empty():feedback.text="The linked dealership is missing.";return
		for car in DealerConfig.available_inventory(shop):stock_ids[str(car.id)]=true
	stock_session=e.authoring;stock_marker_id=marker_id;stock_revision=e.authoring.edit_revision
	stock_dialog.title="Edit stock — "+str(point.get("name","Dealership"))
	stock_search.clear()
	_refresh_stock_list()
	dialog.hide()
	stock_dialog.popup_centered()

func _apply_stock(e) -> void:
	if e._editing_locked() or e.authoring!=stock_session or e.authoring.edit_revision!=stock_revision:
		e._notice("The map changed; reopen the dealership stock editor.");return
	var ids: Array=[]
	for car in Catalog.all():
		if stock_ids.has(str(car.id)):ids.append(str(car.id))
	if e.authoring.set_marker_dealer_stock(stock_marker_id,ids):
		e._refresh_authoring()
		e._notice("Dealership stock saved to the draft. Undo restores the previous stock.")
		open_for(e,stock_marker_id)
	else:e._notice(e.authoring.last_error)

func _refresh_area_fields() -> void:
	var kind:=str(type_input.get_selected_metadata())
	var supported: bool=kind not in ["player_spawn","home","traffic_spawn","arrested_spawn"]
	var custom: bool=str(area_shape_input.get_selected_metadata())=="custom"
	area_shape_input.visible=supported
	radius_input.visible=supported
	radius_input.editable=supported and not custom
	area_help.visible=supported and custom

func _refresh_type_fields() -> void:
	var kind:=str(type_input.get_selected_metadata())
	contract_fields.visible=kind=="contract"
	garage_fields.visible=kind=="garage"
	contact_editor.fields.visible=kind=="contract_contact"
	weight_input.visible=kind=="traffic_spawn"
	race_fields.visible=kind in ["mission","race_start","checkpoint","finish","custom"]
	dealer_fields.visible=kind=="dealership"
	prerequisite_fields.visible=kind in ["home","garage","dealership","mission","fast_travel","fuel","race_start","contract","contract_contact","custom"]
	_refresh_area_fields()
	feedback.text=str({
		"garage":"Set the price and driver level. Only one explicit starter garage per map; it is always free.",
		"contract_contact":"Configure the person and their contracts.",
		"contract":"Choose the job and its delivery marker.",
		"contract_dropoff":"Destination for delivery or getaway contracts.",
		"robbery_target":"Select this location from a robbery contract.",
		"traffic_spawn":"Adjust priority for traffic spawning.",
		"mission":"Link this marker to a race.",
		"fast_travel":"Stationary players can travel between unlocked markers.",
		"dealership":"Link this marker to its dealership forecourt."
	}.get(kind,"Edit this marker's name and description."))

func _select_value(control: OptionButton,value: String) -> void:
	for index in control.item_count:
		if str(control.get_item_metadata(index))==value:
			control.select(index)
			return
	control.select(0)

func _populate_links(e,source: Dictionary) -> void:
	for option in [race_input,required_input,dealer_input]:
		option.clear()
		option.add_item("None")
		option.set_item_metadata(0,"")
	for race in e.authoring.doc.get("races",[]):
		for option in [race_input,required_input]:
			option.add_item(str(race.name)+"  ["+str(race.id)+"]")
			option.set_item_metadata(option.item_count-1,str(race.id))
	for dealer in e.authoring.doc.get("dealerships",[]):
		dealer_input.add_item(str(dealer.get("name",dealer.id))+"  ["+str(dealer.id)+"]")
		dealer_input.set_item_metadata(dealer_input.item_count-1,str(dealer.id))
	contract_destination_input.clear()
	contract_destination_input.add_item("Choose a dropoff marker")
	contract_destination_input.set_item_metadata(0,"")
	for item in e.authoring.doc.get("markers",[]):
		if str(item.get("type",""))!="contract_dropoff" or str(item.get("id",""))==str(source.get("id","")):
			continue
		var caption:=str(item.get("name","Dropoff"))+"  ["+str(item.get("id",""))+"]"
		contract_destination_input.add_item(caption)
		contract_destination_input.set_item_metadata(contract_destination_input.item_count-1,str(item.id))
	var info: Dictionary=source.get("properties",{})
	_select_value(contract_kind_input,str(info.get("contract_kind","courier")))
	_select_value(contract_destination_input,str(info.get("destination_marker_id","")))
	_select_value(race_input,str(info.get("race_id","")))
	_select_value(required_input,str(info.get("required_race","")))
	_select_value(dealer_input,str(info.get("dealer_id","")))

func open_for(e,id: String,offer_id: String="") -> void:
	if not e.source_ready or e._editing_locked():return
	var marker: Dictionary=e.authoring.marker_at_id(id)
	if marker.is_empty():
		e._notice("Place or select a game marker to configure it.")
		return
	marker_id=id
	name_input.text=str(marker.get("name",""))
	description_input.text=str(marker.get("properties",{}).get("description",""))
	_select_value(type_input,str(marker.get("type","custom")))
	contract_fields.visible=str(type_input.get_selected_metadata())=="contract"
	var info: Dictionary=marker.get("properties",{})
	enabled_input.button_pressed=bool(info.get("enabled",true))
	radius_input.value=float(info.get("radius_m",12))
	_select_value(area_shape_input,str(info.get("interaction_shape","circle")))
	layer_input.value=float(info.get("road_layer",0))
	weight_input.value=float(info.get("traffic_weight",3))
	_populate_links(e,marker)
	garage_default.set_pressed_no_signal(bool(info.get("garage_default",false)))
	garage_cost.value=float(info.get("garage_price",0)) if bool(info.get("garage_requires_purchase",false)) else 0
	garage_level.value=float(info.get("garage_required_level",1))
	garage_cost.editable=not garage_default.button_pressed
	garage_level.editable=not garage_default.button_pressed
	_select_value(garage_tier,str(info.get("garage_tier","starter")))
	contact_editor.fields.visible=str(type_input.get_selected_metadata())=="contract_contact"
	contact_editor.open_for(e,marker,offer_id)
	_refresh_type_fields()
	dialog.popup_centered()

func _build_quick_area(e,panel: Node) -> void:
	quick_area_panel=VBoxContainer.new()
	panel.add_child(quick_area_panel)
	_text_label(quick_area_panel,"INTERACTION AREA")
	quick_shape=e._options(quick_area_panel,"Actual gameplay boundary",["circle","square","custom"])
	quick_shape.name="MarkerInteractionShape"
	quick_size=e._number(quick_area_panel,"Size m",4,50,12)
	quick_size.name="MarkerInteractionSize"
	quick_size.step=.5
	quick_size.tooltip_text="Radius for circle; half-width for square. Custom uses vertices."
	quick_hint=Label.new()
	quick_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	quick_area_panel.add_child(quick_hint)
	quick_shape.item_selected.connect(func(_index: int)->void:_apply_quick_area(e))
	quick_size.value_changed.connect(func(_value: float)->void:_apply_quick_area(e))
	quick_area_panel.hide()

func _apply_quick_area(e) -> void:
	if quick_syncing or not e.source_ready or e._editing_locked():return
	var marker: Dictionary=e.authoring.marker_at_id(e.source_id)
	if not Rules.supports_interaction_area(marker):return
	var shape:=str(quick_shape.get_selected_metadata())
	var info: Dictionary=Rules.area_properties(marker.get("properties",{}),shape,quick_size.value)
	if e.authoring.update_marker(e.source_id,{"properties":info}):
		e._refresh_authoring()
	else:
		e._notice(e.authoring.last_error)
		update(e)

func _refresh_quick_area(e,marker: Dictionary) -> void:
	quick_syncing=true
	quick_area_panel.visible=Rules.supports_interaction_area(marker)
	var info: Dictionary=marker.get("properties",{})
	var shape:=str(info.get("interaction_shape","circle"))
	_select_value(quick_shape,shape)
	quick_size.set_value_no_signal(float(info.get("radius_m",12.0)))
	quick_shape.disabled=e._editing_locked()
	quick_size.editable=shape!="custom" and not e._editing_locked()
	quick_hint.text="Drag corner points to fit the area. Size is disabled." if shape=="custom" else ("Size is half the square's width." if shape=="square" else "Size is the circle radius.")
	quick_syncing=false

func update(e) -> void:
	if not is_instance_valid(edit_button):return
	# Native world editor builds UI before the source session is initialized.
	if not e.source_ready or e.authoring==null:
		edit_button.disabled=true
		quick_area_panel.hide()
		return
	var marker: Dictionary=e.authoring.marker_at_id(e.source_id)
	edit_button.disabled=marker.is_empty() or e._editing_locked()
	_refresh_quick_area(e,marker)

func save(e) -> void:
	if e._editing_locked():return
	var source: Dictionary=e.authoring.marker_at_id(marker_id)
	if source.is_empty():return
	var info: Dictionary=source.get("properties",{}).duplicate(true)
	info["enabled"]=enabled_input.button_pressed
	info["description"]=description_input.text.strip_edges()
	var shape:=str(area_shape_input.get_selected_metadata())
	if area_shape_input.visible:
		# Preserve legacy arrival ranges when the dialog is saved unchanged.
		if info.has("interaction_shape") or shape!="circle" or not is_equal_approx(float(info.get("radius_m",12.0)),radius_input.value):
			info=Rules.area_properties(info,shape,radius_input.value)
		else:info["radius_m"]=radius_input.value
	else:
		info.erase("interaction_shape")
		info.erase("interaction_points")
	if int(layer_input.value)==0:info.erase("road_layer")
	else:info["road_layer"]=int(layer_input.value)
	info["traffic_weight"]=int(weight_input.value)
	for pair in [[race_input,"race_id"],[required_input,"required_race"],[dealer_input,"dealer_id"]]:
		var chosen: String=str(pair[0].get_selected_metadata())
		if chosen.is_empty():info.erase(pair[1])
		else:info[pair[1]]=chosen
	if str(type_input.get_selected_metadata())=="garage":
		info.garage_tier=str(garage_tier.get_selected_metadata())
		info.garage_default=garage_default.button_pressed
		info.garage_required_level=1 if garage_default.button_pressed else int(garage_level.value)
		info.garage_requires_purchase=not garage_default.button_pressed and garage_cost.value>0
		if info.garage_requires_purchase:info.garage_price=int(garage_cost.value)
		else:info.erase("garage_price")
		if garage_default.button_pressed:
			info.enabled=true
			info.erase("required_race")
			for other in e.authoring.doc.get("markers",[]):
				if str(other.id)!=marker_id and str(other.type)=="garage" and bool(other.get("properties",{}).get("garage_default",false)):
					feedback.text="Another garage is the starter. Uncheck its default setting first.";return
	else:
		for field in ["garage_default","garage_required_level","garage_requires_purchase","garage_price","garage_tier"]:info.erase(field)
	if str(type_input.get_selected_metadata())!="dealership" or not str(info.get("dealer_id","")).is_empty():info.erase("dealer_inventory")
	if str(type_input.get_selected_metadata())=="contract":
		info["contract_kind"]=str(contract_kind_input.get_selected_metadata())
		var dropoff:=str(contract_destination_input.get_selected_metadata())
		if dropoff.is_empty():info.erase("destination_marker_id")
		else:info["destination_marker_id"]=dropoff
	else:
		info.erase("contract_kind")
		info.erase("destination_marker_id")
	if str(type_input.get_selected_metadata())=="contract_contact":
		info.merge(contact_editor.save_fields(),true)
		var candidate: Dictionary=source.duplicate(true)
		candidate["properties"]=info
		candidate["type"]="contract_contact"
		var warnings: Array[String]=contact_editor.validation_errors(candidate,e.authoring.doc.get("markers",[]))
		if not warnings.is_empty():
			feedback.text="Fix before saving: "+" / ".join(warnings)
			contact_editor.status.text=feedback.text
			return
	else:
		for field in ["offers","contact_style","contact_role","contact_greeting","contact_bio"]:
			info.erase(field)
	if e.authoring.update_marker(marker_id,{
		"name":name_input.text.strip_edges(),
		"type":str(type_input.get_selected_metadata()),
		"properties":info
	}):
		e.source_id=marker_id
		e._refresh_authoring()
		dialog.hide()
		e._notice("Game marker saved. Undo restores its previous configuration.")
	else:
		feedback.text=e.authoring.last_error
