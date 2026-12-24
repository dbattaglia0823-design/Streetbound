extends HBoxContainer
## Shared compact native filters; the menu retains its own authoritative
## candidate set and search input. No mutation of ownership or card IDs.
signal changed
const Metadata=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const RacingStyle=preload("res://scripts/ui/racing_menu_style.gd")
var fields:Dictionary={}
var _search:LineEdit
var _mode:=""
var _rebuilding:=false

func configure(search:LineEdit,mode:String)->void:
	name="VehicleFilters"
	_search=search;_mode=mode
	add_theme_constant_override("separation",6)
	size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for spec in [["brand","Brand: All",125],["class","Road class" if mode=="garage" else "Stock class",103],
		["tag","Tag: All",125],["drive","Drive: All",95]]:
		_field(str(spec[0]),str(spec[1]),int(spec[2]))
	if mode!="garage":_field("availability","Availability",125)
	var clear:=Button.new()
	clear.name="ClearVehicleFilters"
	clear.text="CLEAR"
	clear.custom_minimum_size=Vector2(76,36)
	RacingStyle.button(clear,false,14)
	clear.tooltip_text="Clear search and all vehicle filters."
	clear.pressed.connect(reset)
	add_child(clear)
	_fill("class",["E","D","C","B","A","S"])
	_fill("drive",["AWD","FWD","RWD"])
	if mode!="garage":
		_fill("availability",["Owned","Unowned","Can buy" if mode=="dealer" else "Eligible to buy"])
		fields.availability.tooltip_text="Ownership, driver level and wallet. Catalogue entries may not be stocked locally." if mode=="catalog" else "Owned, unowned or currently purchasable at this shop."

func _field(key:String,caption:String,width:int)->void:
	var field:=OptionButton.new()
	field.name="VehicleFilter"+key.capitalize()
	field.fit_to_longest_item=false
	field.custom_minimum_size=Vector2(width,36)
	field.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	field.tooltip_text=caption+" (combine with other filters)"
	RacingStyle.button(field,false,14)
	field.add_item(caption)
	field.set_item_metadata(0,"")
	field.item_selected.connect(_field_changed)
	fields[key]=field
	add_child(field)

func _field_changed(_index:int)->void:
	if not _rebuilding:changed.emit()

func _fill(key:String,values:Array)->void:
	if not fields.has(key):return
	var field:OptionButton=fields[key]
	var previous:=str(field.get_selected_metadata())
	var caption:=field.get_item_text(0)
	field.clear()
	field.add_item(caption)
	field.set_item_metadata(0,"")
	var next:=0
	for value in values:
		var text:=str(value)
		field.add_item("Class "+text if key=="class" else text)
		var index:=field.item_count-1
		field.set_item_metadata(index,text)
		if text==previous:next=index
	field.select(next)

func set_catalog(entries:Array)->void:
	_rebuilding=true
	var brands:Dictionary={}
	var tags:Dictionary={}
	for entry in entries:
		brands[str(entry.get("brand",""))]=true
		for tag in Metadata.tags(entry):tags[tag]=true
	var brand_names:Array=brands.keys();brand_names.sort()
	var tag_names:Array=tags.keys();tag_names.sort()
	_fill("brand",brand_names)
	_fill("tag",tag_names)
	_rebuilding=false

func values()->Dictionary:
	var result:Dictionary={}
	for key in fields:
		result[key]=str(fields[key].get_selected_metadata())
	return result

func reset()->void:
	_rebuilding=true
	for field in fields.values():field.select(0)
	if is_instance_valid(_search):_search.clear()
	_rebuilding=false
	changed.emit()

## Non-interactive pill row: never swallows a card's focus or click.
static func tag_row(entry:Dictionary)->HBoxContainer:
	var row:=HBoxContainer.new()
	row.name="VehicleTags"
	row.mouse_filter=Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",4)
	for tag in Metadata.primary_tags(entry):
		var shell:=PanelContainer.new()
		shell.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var skin:=RacingStyle.surface(Color("#293139"),Color("#46535b"),4)
		skin.content_margin_left=6;skin.content_margin_right=6
		skin.content_margin_top=1;skin.content_margin_bottom=1
		shell.add_theme_stylebox_override("panel",skin)
		var label:=Label.new()
		label.text=tag
		label.add_theme_font_size_override("font_size",12)
		label.add_theme_color_override("font_color",Color("#b6c5cc"))
		label.mouse_filter=Control.MOUSE_FILTER_IGNORE
		shell.add_child(label)
		row.add_child(shell)
	row.tooltip_text=" · ".join(Metadata.tags(entry))
	return row
