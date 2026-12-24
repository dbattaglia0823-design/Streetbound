extends PanelContainer
## Small, read-only local career summary. Ownership's changed signal drives
## text; the only lightweight timed check hides it behind blocking menus.
const OwnershipModel=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Style=preload("res://scripts/ui/racing_menu_style.gd")
var economy:OwnershipModel
var local_guest:=false
var cash_label:Label
var player_label:Label
var car_label:Label
var _menu_clock:=0.0
var _navigation:Node
var _last_values:Array=[]
var refresh_count:=0

func _ready()->void:
	name="DriverCarProgressHUD"
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	process_mode=Node.PROCESS_MODE_ALWAYS
	var skin:=Style.surface(Color("#101318de"),Color("#48515cb3"),4)
	skin.content_margin_left=8
	skin.content_margin_right=8
	skin.content_margin_top=3
	skin.content_margin_bottom=3
	add_theme_stylebox_override("panel",skin)
	var row:=HBoxContainer.new()
	row.name="CareerValues"
	row.mouse_filter=Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",8)
	add_child(row)
	if local_guest:
		_label(row,"LOCAL GUEST • NO CAREER",11,Style.MUTED)
	elif is_instance_valid(economy):
		cash_label=_label(row,"",16,Style.POSITIVE)
		cash_label.name="Cash"
		_label(row,"|",11,Style.MUTED)
		player_label=_label(row,"",14,Style.TEXT)
		player_label.name="DriverLevel"
		_label(row,"|",11,Style.MUTED)
		car_label=_label(row,"",14,Style.TEXT)
		car_label.name="CarLevel"
		economy.changed.connect(refresh)
		refresh()
	else:
		hide()
		set_process(false)
		return
	_navigation=get_node_or_null("/root/MenuNavigation")
	_update_visibility()

func _label(parent:HBoxContainer,value:String,font_size:int,tint:Color)->Label:
	var label:=Label.new()
	label.text=value
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",tint)
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

static func _cash_text(balance:int)->String:
	# Exact ordinary balances. Extremely large balances stay readable without
	# stretching the status column over the road. Full precision is retained
	# in the garage wallet and underlying economy, never changed here.
	if absi(balance)<1000000000:return OwnershipModel.dollars(balance)
	var suffix:="B"
	var divisor:=1000000000.0
	if absi(balance)>=1000000000000000000:
		suffix="Qi";divisor=1000000000000000000.0
	elif absi(balance)>=1000000000000000:
		suffix="Q";divisor=1000000000000000.0
	elif absi(balance)>=1000000000000:
		suffix="T";divisor=1000000000000.0
	return "$%.2f%s"%[float(balance)/divisor,suffix]

func refresh()->void:
	if not is_instance_valid(economy) or not is_instance_valid(cash_label):return
	var values:Array=[economy.balance,economy.player_level(),economy.active_car_level(),economy.active_id]
	if values==_last_values:return
	_last_values=values
	cash_label.text=_cash_text(int(values[0]))
	player_label.text="DRIVER LV %d"%int(values[1])
	car_label.text="CAR LV %d"%int(values[2])
	refresh_count+=1

func _update_visibility()->void:
	var blocked:=get_tree().paused or (is_instance_valid(_navigation) and bool(_navigation.call("blocks_driving")))
	visible=not blocked

func _process(delta:float)->void:
	_menu_clock+=delta
	if _menu_clock<.10:return
	_menu_clock=0.0
	_update_visibility()
