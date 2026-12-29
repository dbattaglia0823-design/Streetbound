extends PanelContainer
## Compact on-location race entry. The production race remains the only owner
## of can_stage/start_race; this view never bypasses game or speed conditions.
signal hide_requested
const Preview = preload("res://scripts/ui/race_route_preview.gd")
const Difficulty = preload("res://scripts/world/race_difficulty.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const WIDTH := 338.0
var host: Node
var data: Dictionary = {}
var start_button: Button
var name_label: Label
var kind_label: Label
var distance_label: Label
var format_label: Label
var entry_label: Label
var rewards_label: Label
var best_label: Label
var description_label: Label
var hint_label: Label
var route_preview: Control
var close_button: Button
var dynamic_notice:Label
var standard_start_button:Button
var _displayed_dynamic_id:=""
var difficulty_block: VBoxContainer
var difficulty_hint: Label
var difficulty_buttons: Dictionary={}
var _difficulty_course_m: float=-1.0
var _shown_difficulty: String=""
var _described_course_m: float=-2.0

func _ready() -> void:
	name = "RaceStartSidePanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	var skin := _style(Color("#12161c", .96), RacingStyle.ACCENT)
	skin.content_margin_left = 12
	skin.content_margin_right = 12
	skin.content_margin_top = 10
	skin.content_margin_bottom = 10
	skin.shadow_color = Color(0, 0, 0, .34)
	skin.shadow_size = 11
	add_theme_stylebox_override("panel", skin)
	var body := VBoxContainer.new()
	body.name = "EventContent"
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var title_row := HBoxContainer.new()
	title_row.name = "Header"
	body.add_child(title_row)
	var title := _label(title_row, "▦  RACE START", 17, Color("#ff9e53"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_button = Button.new()
	close_button.name = "CloseRaceCard"
	close_button.text = "×"
	close_button.tooltip_text = "Hide event details (press H to restore)"
	close_button.flat = true
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.custom_minimum_size = Vector2(28, 26)
	close_button.pressed.connect(func() -> void: hide_requested.emit())
	title_row.add_child(close_button)
	var hero := Control.new()
	hero.name = "RaceHeroGraphic"
	hero.clip_contents = true
	hero.custom_minimum_size = Vector2(0, 146)
	body.add_child(hero)
	route_preview = Control.new()
	route_preview.name = "LiveRaceRoute"
	route_preview.set_script(Preview)
	route_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(route_preview)
	# Apply full-rect anchors after parenting: otherwise the preview can
	# inherit viewport-sized offsets instead of the 146px hero frame.
	route_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The course occupies the entire card map; event title and category live
	# above it rather than hiding the road network under a decorative shade.
	name_label = _label(body,"STREET RACE",20,RacingStyle.TEXT)
	name_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	name_label.max_lines_visible=2
	kind_label = _label(body,"EVENT",11,RacingStyle.ACCENT)
	body.move_child(name_label,1)
	body.move_child(kind_label,2)
	var facts := GridContainer.new()
	facts.columns = 2
	facts.name = "RaceFacts"
	facts.add_theme_constant_override("h_separation", 11)
	facts.add_theme_constant_override("v_separation", 4)
	body.add_child(facts)
	distance_label = _fact(facts, "DISTANCE")
	format_label = _fact(facts, "FORMAT")
	entry_label = _fact(facts, "ENTRY")
	rewards_label = _fact(facts, "REWARDS")
	best_label = _label(body, "BEST  —", 11, Color("#b8cad5"))
	best_label.custom_minimum_size.y = 17
	description_label = _label(body, "", 12, Color("#ced9dd"))
	description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description_label.max_lines_visible = 2
	description_label.custom_minimum_size.y = 36
	description_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	difficulty_block=VBoxContainer.new()
	difficulty_block.name="RaceDifficultySelector"
	difficulty_block.add_theme_constant_override("separation",3)
	body.add_child(difficulty_block)
	_label(difficulty_block,"DIFFICULTY  /  1  2  3  •  L3 CYCLE",10,Color("#8fa8b8"))
	var difficulty_row:=HBoxContainer.new()
	difficulty_row.add_theme_constant_override("separation",4)
	difficulty_block.add_child(difficulty_row)
	for value in Difficulty.CHOICES:
		var button:=Button.new()
		button.name="Difficulty"+str(value).capitalize()
		button.text=str(value).to_upper()
		button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y=29
		RacingStyle.button(button,value==Difficulty.DEFAULT,12)
		button.pressed.connect(_on_difficulty.bind(value))
		difficulty_row.add_child(button)
		difficulty_buttons[value]=button
	difficulty_hint=_label(difficulty_block,"",11,RacingStyle.MUTED)
	difficulty_block.hide()
	dynamic_notice=_label(body,"",12,Color("#ffad54"))
	dynamic_notice.name="DynamicRaceNotice"
	dynamic_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	dynamic_notice.max_lines_visible=3
	dynamic_notice.hide()
	start_button = Button.new()
	start_button.name = "StartRaceButton"
	start_button.text = _start_text("START RACE")
	start_button.custom_minimum_size.y = 44
	RacingStyle.button(start_button,true,16)

	start_button.pressed.connect(_on_start)
	body.add_child(start_button)
	standard_start_button=Button.new()
	standard_start_button.name="StandardRaceStart"
	standard_start_button.text="START STANDARD RACE"
	standard_start_button.custom_minimum_size.y=32
	RacingStyle.button(standard_start_button,false,13)
	standard_start_button.pressed.connect(_on_start.bind(true))
	body.add_child(standard_start_button)
	standard_start_button.hide()
	hint_label = _label(body, "", 10, Color("#9fb3c1"))
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.custom_minimum_size.y = 19
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	visible = false
	visibility_changed.connect(_load_visible_course)

func _load_visible_course() -> void:
	if is_visible_in_tree() and is_instance_valid(host) and not _map_loaded:
		_refresh_course(true)
	if is_instance_valid(start_button):update_eligibility()

func _style(background: Color, outline: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = outline
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	return style

func _label(parent: Node, value: String, font_size: int, color: Color) -> Label:
	var item := Label.new()
	item.text = value
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_theme_color_override("font_color", color)
	item.add_theme_font_size_override("font_size", font_size)
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(item)
	return item

func _fact(parent: GridContainer, title: String) -> Label:
	var slot := VBoxContainer.new()
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.add_theme_constant_override("separation", 0)
	parent.add_child(slot)
	_label(slot, title, 10, Color("#8fa8b8"))
	var value := _label(slot, "—", 14, Color("#ffffff"))
	value.custom_minimum_size.y = 23
	return value

func _start_shortcut_hint()->String:
	var controls:=get_node_or_null("/root/Controls")
	return str(controls.call("shortcut_hint","interact",true)) if is_instance_valid(controls) and controls.has_method("shortcut_hint") else "F / R3"

func _start_text(prefix:String)->String:
	var shortcut:=_start_shortcut_hint()
	return prefix+("   ["+shortcut+"]" if not shortcut.is_empty() else "")

func _refresh_best()->void:
	var seconds:=float(data.get("best_seconds",0.0))
	if is_instance_valid(host):
		if host.has_method("personal_best_seconds"):seconds=float(host.call("personal_best_seconds"))
		elif data.has("best_seconds"):
			var economy:Object=host.get("economy") as Object
			if is_instance_valid(economy):seconds=float(economy.get("best_quarter_mile"))
	var label_text:="BEST  %.2fs"%seconds if seconds>0.0 else "BEST  —"
	if best_label.text!=label_text:best_label.text=label_text

func configure_event(race: Node, info: Dictionary) -> void:
	host = race
	_map_loaded=false
	_shown_difficulty=""
	_difficulty_course_m=-1.0
	_described_course_m=-2.0
	data = info.duplicate(true)
	name_label.text = str(data.get("title", "Street Race"))
	kind_label.text = str(data.get("type", "Street Event")).to_upper()
	var distance: float = maxf(0.0, float(data.get("distance_m", 0.0)))
	distance_label.text = "%.2f MI" % (distance / 1609.344) if distance > 0.0 else "—"
	format_label.text = str(data.get("format", "Time Trial"))
	entry_label.text = str(data.get("entry", "FREE"))
	rewards_label.text = str(data.get("rewards", "PRACTICE"))
	description_label.text = str(data.get("description", "Complete the course."))
	_refresh_best()
	start_button.text = _start_text("START LAP" if bool(data.get("lap",false)) else "START RACE")
	_refresh_course(false)
	refresh_difficulty()
	update_eligibility()

var _map_loaded:=false

func _on_difficulty(value:String) -> void:
	if is_instance_valid(host) and host.has_method("set_selected_difficulty"):
		if bool(host.call("set_selected_difficulty",value)):refresh_difficulty()

func refresh_difficulty() -> void:
	if not is_instance_valid(difficulty_block):return
	var supported:=is_instance_valid(host) and host.has_method("set_selected_difficulty")
	difficulty_block.visible=supported
	if not supported:return
	var selected:=str(host.get("selected_difficulty"))
	var selection_changed:=selected!=_shown_difficulty
	if selection_changed:
		for key in difficulty_buttons:
			RacingStyle.button(difficulty_buttons[key],key==selected,12)
		_shown_difficulty=selected
	if host.has_method("difficulty_description") and (selection_changed or _described_course_m!=_difficulty_course_m):
		difficulty_hint.text=str(host.call("difficulty_description",_difficulty_course_m))
		_described_course_m=_difficulty_course_m

func _refresh_course(resolve_authored: bool) -> void:
	if not is_instance_valid(host) or not is_instance_valid(route_preview):return
	var course: PackedVector2Array=data.get("route",PackedVector2Array())
	var gates:=PackedVector2Array()
	if host.has_method("preview_course"):
		gates=host.get("checkpoints")
		course=host.call("preview_course") if resolve_authored else PackedVector2Array()
	var map_model: RefCounted=null
	if resolve_authored:
		var hud:=get_tree().get_first_node_in_group("streetbound_world_map_hud")
		map_model=hud.get("model") as RefCounted if is_instance_valid(hud) and hud.get("world")==host.get("world") else Preview.model_for(host.get("world"))
	route_preview.call("set_course",course,bool(data.get("closed",false)),map_model,gates)
	if resolve_authored:
		_map_loaded=true
		if course.size()>=2:
			var length:=0.0
			for i in range(1,course.size()):length+=course[i-1].distance_to(course[i])
			if bool(data.get("closed",false)):length+=course[-1].distance_to(course[0])
			_difficulty_course_m=length
			var definition: Variant=host.get("definition")
			if definition is Dictionary:length*=float(definition.get("laps",1))
			distance_label.text="%.2f MI"%(length/1609.344)
		else:distance_label.text="ROUTE UNAVAILABLE"
		refresh_difficulty()

func update_eligibility() -> void:
	if not is_instance_valid(start_button):
		return
	if not _map_loaded and is_instance_valid(host) and is_visible_in_tree():_refresh_course(true)
	# Query the authoritative event record whenever the card is revisited.
	_refresh_best()
	var can_start: bool = is_instance_valid(host) and host.has_method("can_stage") and not get_tree().paused
	if can_start:
		can_start = bool(host.call("can_stage"))
	start_button.disabled = not can_start
	refresh_difficulty()
	_displayed_dynamic_id=""
	dynamic_notice.hide()
	standard_start_button.hide()
	start_button.text=_start_text("START LAP" if bool(data.get("lap",false)) else "START RACE")
	if is_instance_valid(host) and host.has_method("dynamic_race_offer") and host.has_method("dynamic_race_notice") and host.has_method("set_dynamic_race_displayed"):
		var row:Dictionary=host.call("dynamic_race_offer") if can_start and is_visible_in_tree() else {}
		_displayed_dynamic_id=str(row.get("id",""))
		host.call("set_dynamic_race_displayed",_displayed_dynamic_id)
		if not _displayed_dynamic_id.is_empty():
			dynamic_notice.text=str(host.call("dynamic_race_notice"))
			dynamic_notice.show()
			start_button.text=_start_text("START LIVE EVENT")
			standard_start_button.show()
			standard_start_button.disabled=false
		elif host.has_method("dynamic_start_feedback"):
			var feedback:=str(host.call("dynamic_start_feedback"))
			if not feedback.is_empty() and is_visible_in_tree():
				dynamic_notice.text=feedback
				dynamic_notice.show()
	var shortcut:=_start_shortcut_hint()
	hint_label.text = (shortcut+" START   ·   H HIDE" if not shortcut.is_empty() else "CLICK START   ·   H HIDE") if can_start else "START ZONE  ·  15 MPH MAX"

func _on_start(standard:bool=false) -> void:
	if not is_instance_valid(host) or get_tree().paused:
		return
	if host.has_method("can_stage") and host.has_method("start_race"):
		if bool(host.call("can_stage")):
			if host.has_method("set_dynamic_race_displayed"):
				host.call("start_race","" if standard else _displayed_dynamic_id)
			else:host.call("start_race")
