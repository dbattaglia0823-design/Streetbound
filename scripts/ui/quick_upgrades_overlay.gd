extends CanvasLayer
## In-game, anywhere-accessible six-slot quick swap overlay.
## This view uses real owned parts and changes live stats in place: no car
## respawn, lost momentum, gear reset or teleport during a hot swap.
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Progress = preload("res://scripts/vehicle/race_progression.gd")
const PerformanceStats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const UpgradePreview=preload("res://scripts/vehicle/upgrade_preview_stats.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
const RacingStyle = preload("res://scripts/ui/racing_menu_style.gd")
const DESIGN := Vector2(1180.0, 660.0)
const QUICK_SLOTS := ["engine","turbo","transmission","tires","suspension","nitrous"]
const SLOT_NAMES := {
	"engine":"ENGINE", "turbo":"INDUCTION", "transmission":"TRANSMISSION",
	"tires":"TIRES", "suspension":"SUSPENSION", "nitrous":"NITROUS"
}
const SLOT_ICONS := {
	"engine":"⚙", "turbo":"◉", "transmission":"⇄",
	"tires":"◎", "suspension":"↕", "nitrous":"✦"
}
const INK := RacingStyle.TEXT
const SUBTLE := RacingStyle.MUTED
const ORANGE := Color("#ff293e")
const UPGRADE_EDGE := Color("#77818b")
const UPGRADE_PANEL := Color("#101317")
var economy: Ownership
var vehicle: VehicleController2D
var launch_button: Button
var overlay: Control
var frame: Panel
var car_preview: TextureRect
var current_performance
var car_name: Label
var header_car_name: Label
var feedback: Label
var slot_buttons: Dictionary = {}
var slot_bars: Dictionary = {}
var picker: Panel
var inventory_view:OptionButton
var favorite_button:Button
var batch_button:Button
var marked:Dictionary={}
var confirmation:ConfirmationDialog
var pending_sale:Array=[]
var picker_title: Label
var picker_status: Label
var picker_parts: GridContainer
var slot_captions: Dictionary = {}
var _icon_cache: Dictionary = {}
const TILE_SIZE := 210.0
const TILE_HEIGHT := 150.0
const PAGE_SIZE := 36
const INVENTORY_ACCENT := Color("#c64cff")
var picker_remove: Button
var comparison_panel: Panel
var comparison_title: Label
var comparison_changes:Control
var comparison_change_rows:Array[Dictionary]=[]
var comparison_change_labels:Dictionary={}
var comparison_rating_labels:Dictionary={}
var comparison_empty:Label
var comparison_dyno_panel:Control
var comparison_dyno_toggle:Button
var comparison_axes: Array[Label] = []
var duplicate_sell: Button
var comparison_template_id := ""
var comparison_item_uid := ""
var show_catalog := false
var catalog_toggle: Button
var part_lock: Button
var rarity_filter: OptionButton
var inventory_search: LineEdit
var inventory_sort: OptionButton
var locker:Panel
var locker_link:Button
var inbox_page:=0
var build_name:LineEdit
var locker_message:Label
var locker_items:ItemList
var build_list:OptionButton
var page_key:=""
var locker_info:Label
var inventory_locked: CheckButton
var inventory_categories: Dictionary = {}
var inventory_summary: Label
var page_text: Label
var page_back: Button
var page_next: Button
var inventory_page := 0
var inventory_equip: Button
var comparison_art: TextureRect
var comparison_rarity: Label
var comparison_role: Label
var inventory_feedback: Label
var comparison_graphs: Array[Line2D] = []
var selected_slot := "engine"
var last_car_id := ""
var _owns_pause := false
var pause_menu: CanvasLayer
var _online_input_lock:=false
var _prior_external_input:=false
@onready var online_session: Node=get_node_or_null("/root/OnlineSession")
var last_result := ""


func _ready() -> void:
	name = "QuickUpgradesOverlay"
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 18
	launch_button = Button.new()
	launch_button.name = "OpenQuickUpgrades"
	launch_button.text = "UPGRADES  [ U ]"
	launch_button.add_theme_font_size_override("font_size", 13)
	launch_button.custom_minimum_size = Vector2(190.0, 36.0)
	launch_button.pressed.connect(open_menu)
	_style_button(launch_button, false)
	add_child(launch_button)
	overlay = Control.new()
	overlay.name = "QuickUpgradeBackdrop"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var dimmer := ColorRect.new()
	dimmer.name = "WorldDimmer"
	dimmer.color = Color(0.01,0.02,0.025,0.63)
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dimmer)
	frame = Panel.new()
	frame.name = "UpgradeFrame"
	frame.size = DESIGN
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_theme_stylebox_override("panel", _panel_style(
		Color(0.035,0.045,0.055,0.98), UPGRADE_EDGE, 1, 2))
	overlay.add_child(frame)
	_build_layout()
	overlay.visible = false
	get_node("/root/MenuNavigation").register_scope(overlay,18,close_menu)
	get_node("/root/MenuNavigation").register_scope(picker,19,_controller_close_picker)
	get_viewport().size_changed.connect(_resize)
	_resize()
	if is_instance_valid(economy):
		economy.changed.connect(refresh)
	refresh()


func _panel_style(background: Color, edge: Color, width: int, rounding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = edge
	style.set_border_width_all(width)
	style.set_corner_radius_all(rounding)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


func _label(parent: Node, value: String, font_size: int, color: Color,
		at: Vector2, dimensions: Vector2) -> Label:
	var node := Label.new()
	# Explicit tile typography avoids inherited theme padding and font metrics.
	node.add_theme_font_override("font",ThemeDB.fallback_font)
	node.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
	node.add_theme_constant_override("outline_size",0)
	node.add_theme_constant_override("line_spacing",0)
	node.add_theme_font_size_override("font_size",font_size)
	node.text = value
	node.add_theme_color_override("font_color",color)
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.clip_text = true
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	node.position = at
	node.size = dimensions
	return node


func _style_button(node: Button, selected: bool) -> void:
	RacingStyle.button(node,selected,node.get_theme_font_size("font_size"))
	var normal := _panel_style(Color("#361217") if selected else UPGRADE_PANEL,ORANGE if selected else UPGRADE_EDGE,2 if selected else 1,2)
	normal.set_content_margin_all(6)
	if selected:
		normal.shadow_color = Color(1.0,0.06,0.12,0.38)
		normal.shadow_size = 7
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#48171e")
	hover.border_color = ORANGE
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#671c25")
	var focus := _panel_style(Color.TRANSPARENT,ORANGE,2,2)
	focus.draw_center = false
	node.add_theme_stylebox_override("normal",normal)
	node.add_theme_stylebox_override("hover",hover)
	node.add_theme_stylebox_override("pressed",pressed)
	node.add_theme_stylebox_override("focus",focus)
	for color_key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		node.add_theme_color_override(color_key,INK)
	# Multi-line part descriptions retain their existing wrapping/width.
	node.clip_text=false

func _make_button(parent: Node, title: String, at: Vector2,
		dimensions: Vector2, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.position = at
	button.size = dimensions
	button.pressed.connect(action)
	_style_button(button,false)
	parent.add_child(button)
	return button


# Authored vector part silhouettes: no font glyph or external artwork dependency.
func _part_icon(slot: String) -> Texture2D:
	if _icon_cache.has(slot):
		return _icon_cache[slot] as Texture2D
	# Preserve concept art and inline SVG fallbacks.
	var art_path := preload("res://scripts/visual/skyline_assets.gd").path(slot)
	if ResourceLoader.exists(art_path,"Texture2D"):
		var art := load(art_path) as Texture2D
		if art != null:
			_icon_cache[slot] = art
			return art
	var shapes: Dictionary = {
		"engine": '<path d="M9 38l17-16 38 2 15 14-7 30-42 10L9 63z" fill="url(#dark)"/><path d="M23 22l13-10 35 8 6 14-40 6z" fill="url(#steel)"/><path d="M13 34l24 6-5 31-19-8z" fill="url(#metal)"/><path d="M38 41l37-8-6 28-35 10z" fill="url(#steel)"/><path d="M28 24l11-8 25 7-9 9z" fill="#29343c"/><path d="M41 18l-6 9m14-7l-6 9m14-7l-6 9" stroke="#a6bdc7" stroke-width="3"/><path d="M42 46l27-6m-29 13l27-6m-29 13l27-6" stroke="#465864" stroke-width="3"/><circle cx="23" cy="56" r="9" fill="url(#steel)"/><circle cx="23" cy="56" r="4" fill="#28333d"/><path d="M12 40l-5 2v14l6 2M71 27l8 1 4 10" fill="none" stroke="#bccbd1" stroke-width="4"/>',
		"turbo": '<path d="M46 12q24 0 30 18l-2 15-14-4q2 22-18 31Q12 79 7 50 3 23 28 15z" fill="url(#steel)"/><path d="M60 16h19v20H62z" fill="url(#metal)"/><ellipse cx="80" cy="26" rx="5" ry="10" fill="#2a3842"/><circle cx="36" cy="44" r="25" fill="url(#dark)"/><circle cx="36" cy="44" r="20" fill="url(#steel)"/><g fill="#405360"><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(0 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(40 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(80 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(120 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(160 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(200 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(240 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(280 36 44)"/><path d="M36 26q9 9 2 17l-2 1-4-15z" transform="rotate(320 36 44)"/></g><circle cx="36" cy="44" r="5" fill="url(#metal)"/><path d="M16 62q11 10 24 6" stroke="#e5edf2" fill="none" stroke-width="2"/>',
		"supercharger": '<path d="M8 31l15-13 44 4 13 14-3 25-17 13-41-9L8 54z" fill="url(#steel)"/><rect x="20" y="25" width="43" height="32" rx="5" fill="url(#metal)"/><path d="M23 30h35v23H23z" fill="#26343e"/><g fill="url(#steel)"><path d="M26 32q11-6 14 3t-4 16q-9 3-10-7z"/><path d="M43 32q11-6 14 3t-4 16q-9 3-10-7z"/></g><path d="M23 57h40M18 63h40" stroke="#d2dde3" stroke-width="3"/><path d="M63 32h10v21H63" fill="#506775"/><circle cx="73" cy="43" r="13" fill="url(#dark)"/><circle cx="73" cy="43" r="9" fill="url(#steel)"/><circle cx="73" cy="43" r="3" fill="#26343e"/><path d="M12 35h8v12h-8z" fill="url(#metal)"/>',
		"transmission": '<path d="M8 27l18-10 22 8 12 12 19 5v9l-19 8-13 12-22 1L8 62z" fill="url(#metal)"/><ellipse cx="17" cy="44" rx="12" ry="22" fill="url(#steel)"/><ellipse cx="16" cy="44" rx="8" ry="15" fill="#25343f"/><path d="M29 22l-4 45m15-42l-4 41m14-33l-4 27m13-21l-3 17" fill="none" stroke="#d6e0e6" stroke-width="4"/><path d="M27 34l20 5 8 9-10 10-19 3" fill="none" stroke="#485865" stroke-width="3"/><rect x="76" y="43" width="8" height="7" rx="1" fill="url(#steel)"/>',
		"tires": '<ellipse cx="49" cy="44" rx="30" ry="34" fill="url(#dark)"/><path d="M48 10L35 12Q6 18 7 46q0 27 28 31l14 1z" fill="url(#dark)"/><ellipse cx="49" cy="44" rx="25" ry="29" fill="#151e26"/><ellipse cx="49" cy="44" rx="19" ry="22" fill="url(#steel)"/><ellipse cx="49" cy="44" rx="15" ry="18" fill="#26343e"/><g stroke="#b6c6ce" stroke-width="4"><path d="M49 44l-2-18m2 18 5-17" transform="rotate(0 49 44)"/><path d="M49 44l-2-18m2 18 5-17" transform="rotate(72 49 44)"/><path d="M49 44l-2-18m2 18 5-17" transform="rotate(144 49 44)"/><path d="M49 44l-2-18m2 18 5-17" transform="rotate(216 49 44)"/><path d="M49 44l-2-18m2 18 5-17" transform="rotate(288 49 44)"/></g><ellipse cx="49" cy="44" rx="5" ry="6" fill="url(#metal)"/><path d="M18 23l9 4M12 35l11 3M12 48l10 3M16 61l9 2M24 70l7 1" stroke="#70818a" stroke-width="3"/>',
		"suspension": '<g transform="rotate(23 44 44)"><path d="M36 8h16v12H36zm-3 62h22v10H33z" fill="url(#steel)"/><path d="M44 15v59" stroke="#cbd6da" stroke-width="10"/><rect x="35" y="40" width="18" height="34" rx="3" fill="url(#metal)"/><path d="M28 22q16-8 32 0L28 31q16 5 32 0L28 41q16 5 32 0L28 51q16 5 32 0L28 61q16 5 32 0" fill="none" stroke="#751c26" stroke-width="8"/><path d="M28 22q16-8 32 0L28 31q16 5 32 0L28 41q16 5 32 0L28 51q16 5 32 0L28 61q16 5 32 0" fill="none" stroke="url(#gold)" stroke-width="5" stroke-linecap="round"/></g>',
		"nitrous": '<g transform="rotate(24 44 44)"><rect x="27" y="19" width="35" height="62" rx="16" fill="url(#blue)"/><path d="M38 19V8h13v11M36 8h20" stroke="#b9c9d3" stroke-width="4" fill="none"/><path d="M55 8h8v6h-8" fill="url(#gold)"/><path d="M32 29v37" stroke="#90d0ed" stroke-width="3" stroke-linecap="round"/><rect x="30" y="40" width="29" height="21" rx="2" fill="#e3ecf0"/><path d="M46 42l-9 9h8l-4 8 11-12h-8z" fill="#28638b"/><path d="M28 70h33" stroke="#193f5e" stroke-width="4"/></g>',
		"chassis": '<path d="M20 10h48l12 19-11 49H19L8 29zM20 10l49 68M68 10L19 78M12 32h64M15 57h58" fill="none" stroke="url(#steel)" stroke-width="5" stroke-linejoin="round"/><path d="M20 10h48M19 78h50" stroke="#ff3948" stroke-width="4"/>',
		"bumpers": '<path d="M8 30q36-17 72 0l-5 27-14 10H27L13 57z" fill="url(#steel)"/><path d="M19 39h50l-7 16H26z" fill="#2a414e"/><path d="M10 31q34-14 68 0M18 58h10m32 0h10" stroke="#d3e4eb" stroke-width="4" fill="none"/>',
		"protection": '<path d="M44 8l31 12v23q0 23-31 38Q13 66 13 43V20z" fill="url(#metal)"/><path d="M44 19l20 8v16q0 15-20 26Q24 58 24 43V27z" fill="#c4d8e0"/><path d="M33 43l8 8 15-19" fill="none" stroke="#416b80" stroke-width="5" stroke-linecap="round"/>',
		"cargo": '<rect x="9" y="24" width="70" height="49" rx="6" fill="url(#metal)"/><path d="M30 24V14h28v10M9 43h70" fill="none" stroke="#ccdde4" stroke-width="4"/><path d="M23 35h8v19h-8zm34 0h8v19h-8z" fill="#e8ae61"/><path d="M17 63h54" stroke="#526b79" stroke-width="3"/>'
	}
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="176" height="176" viewBox="0 0 88 88"><defs><linearGradient id="steel" x2=".8" y2="1"><stop stop-color="#eff5f8"/><stop offset=".42" stop-color="#8da4b3"/><stop offset=".7" stop-color="#d1dce3"/><stop offset="1" stop-color="#4a5d6b"/></linearGradient><linearGradient id="metal" x2="1" y2="1"><stop stop-color="#adbfca"/><stop offset=".55" stop-color="#5e7686"/><stop offset="1" stop-color="#2d414f"/></linearGradient><linearGradient id="dark" x2="1" y2="1"><stop stop-color="#556571"/><stop offset=".55" stop-color="#242f38"/><stop offset="1" stop-color="#111920"/></linearGradient><linearGradient id="gold" x2="0" y2="1"><stop stop-color="#ffb0b5"/><stop offset="1" stop-color="#c92337"/></linearGradient><linearGradient id="blue" x2="1" y2="0"><stop stop-color="#173e60"/><stop offset=".4" stop-color="#70b8df"/><stop offset=".75" stop-color="#346eaa"/><stop offset="1" stop-color="#163a57"/></linearGradient></defs><ellipse cx="44" cy="78" rx="32" ry="5" fill="#000" opacity=".25"/><g stroke="#18232a" stroke-width="1.5" stroke-linejoin="round">'+str(shapes.get(slot,shapes["engine"]))+'</g></svg>'
	var image := Image.new()
	if image.load_svg_from_string(svg) != OK:
		return null
	var texture := ImageTexture.create_from_image(image)
	_icon_cache[slot] = texture
	return texture


func _part_art_slot(template:Dictionary)->String:
	return "supercharger" if str(template.get("slot",""))=="turbo" and Parts.induction_type(template)=="supercharger" else str(template.get("slot",selected_slot))

func _tile_icon(parent: Control, slot: String, at: Vector2, extent: float) -> void:
	var art := TextureRect.new()
	art.name = "PartIcon"
	art.texture = _part_icon(slot)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.position = at
	art.size = Vector2.ONE*extent
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)


func _center_label(parent: Control, value: String, font_size: int, color: Color, at: Vector2, dimensions: Vector2) -> Label:
	var node := _label(parent,value,font_size,color,at,dimensions)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return node


# Tile labels are not container children. Fit their actual shaped geometry
# into fixed design-space slots, including headless or fallback fonts that
# report a minimum height larger than the requested font size.
func _fit_tile_label(node: Label, slot: Rect2, wrapped: bool) -> void:
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_inside_tree():
		return
	node.scale = Vector2.ONE
	node.position = slot.position
	node.size = slot.size
	var font := node.get_theme_font("font")
	var pixels := node.get_theme_font_size("font_size")
	var natural := node.get_combined_minimum_size()
	if not wrapped:
		var measured := font.get_string_size(node.text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels)
		natural.x = maxf(natural.x,measured.x+2.0)
		natural.y = maxf(natural.y,font.get_height(pixels))
	node.size = Vector2(maxf(slot.size.x,natural.x),maxf(slot.size.y,natural.y))
	# Godot can clamp size to a larger minimum than the requested rectangle.
	# Use the real resulting dimensions, not an assumed font pixel height.
	var extent := node.size
	var factor := minf(1.0,minf(slot.size.x/maxf(extent.x,1.0),slot.size.y/maxf(extent.y,1.0)))
	node.scale = Vector2.ONE*factor
	node.position = slot.position+(slot.size-extent*factor)*.5


func _tile_label(parent: Button,value: String,font_size: int,color: Color,slot: Rect2,wrapped := false) -> Label:
	var node := _center_label(parent,value,font_size,color,slot.position,slot.size)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrapped else TextServer.AUTOWRAP_OFF
	node.clip_text = false
	node.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	# Save the allocated slot for the final pass after the tile enters its
	# real theme/tree. Labels retain full names and all stat values.
	node.set_meta("tile_text_slot",slot)
	node.set_meta("tile_text_wrap",wrapped)
	return node


func _fit_tile_text(button: Button) -> void:
	if not is_instance_valid(button) or button.is_queued_for_deletion():
		return
	for child in button.get_children():
		if child is Label and child.has_meta("tile_text_slot"):
			_fit_tile_label(child as Label,child.get_meta("tile_text_slot"),bool(child.get_meta("tile_text_wrap")))


func _part_tile(button: Button, template: Dictionary, state: String, _detail: String) -> void:
	button.custom_minimum_size = Vector2(TILE_SIZE,TILE_HEIGHT)
	button.clip_contents=true
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.text = ""
	_style_button(button,false)
	var rarity := str(template.get("rarity","Common"))
	var tint := Parts.rarity_color(rarity)
	var normal := _panel_style(UPGRADE_PANEL,tint,2,7)
	normal.set_content_margin_all(0)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#202331")
	hover.shadow_color = Color(tint,.45)
	hover.shadow_size = 4
	button.add_theme_stylebox_override("normal",normal)
	button.add_theme_stylebox_override("hover",hover)
	button.add_theme_stylebox_override("pressed",hover)
	button.add_theme_stylebox_override("disabled",normal)
	var focus := _panel_style(Color.TRANSPARENT,Color.WHITE,2,7)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus",focus)
	var title := _tile_label(button,str(template.get("name","PART")),15,INK,Rect2(7,4,196,24))
	title.name="PartName"
	var rarity_text := rarity.to_upper()
	if template.has("item_uid"):
		rarity_text += "  ·  #"+str(template.item_uid).trim_prefix("up-")
		if template.get("favorite",false):rarity_text+="  ★"
		if marked.has(template.item_uid):rarity_text+="  ✓"
		elif template.has("acquired") and int(str(template.item_uid).trim_prefix("up-"))>=economy.next_part_uid-10:rarity_text+="  NEW"
	var rarity_label := _tile_label(button,rarity_text,12,tint,Rect2(7,29,196,18))
	rarity_label.name="PartRarity"
	_tile_icon(button,_part_art_slot(template),Vector2(5,49),76)
	if template.has("finish"):
		var finishes := [Color.WHITE,Color("#ffe4c4"),Color("#c8eaff"),Color("#edd2ff")]
		var icon := button.get_node("PartIcon") as TextureRect
		icon.modulate = finishes[int(template.finish)]
	var rows := Parts.summary(template).split("   /   ",false)
	var row_height := minf(19.0,78.0/maxf(1.0,float(rows.size())))
	for i in rows.size():
		var stat := _tile_label(button,rows[i],12,INK,Rect2(83,49+i*row_height,120,row_height))
		stat.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		stat.name="PartStat%d"%i
	if bool(template.get("locked",false)):
		state = "LOCKED / "+state
	if selected_slot in Parts.BLACK_MARKET_SLOTS and state=="BUY":
		state += " / "+Ownership.dollars(int(template.get("price_usd",0)))
	var footer := _tile_label(button,state,11,Color("#52e79c") if state.contains("INSTALLED") else SUBTLE,Rect2(7,130,196,16))
	footer.name="PartState"
	picker_parts.add_child(button)
	_fit_tile_text(button)
	_fit_tile_text.call_deferred(button)

func _accent_line(parent: Control, points: PackedVector2Array, color: Color, width: float = 1.0) -> void:
	var line := Line2D.new()
	line.points = points
	line.default_color = color
	line.width = width
	line.antialiased = true
	parent.add_child(line)


func _build_layout() -> void:
	_accent_line(frame,PackedVector2Array([Vector2(0,55),Vector2(0,18),Vector2(18,0),Vector2(240,0)]),ORANGE,2.0)
	_accent_line(frame,PackedVector2Array([Vector2(940,660),Vector2(1162,660),Vector2(1180,642),Vector2(1180,605)]),ORANGE,2.0)
	_label(frame,"///",35,ORANGE,Vector2(38,19),Vector2(68,40))
	_label(frame,"UPGRADES",31,INK,Vector2(105,16),Vector2(310,42))
	_label(frame,"VEHICLE MODIFICATION SYSTEM",11,SUBTLE,Vector2(107,54),Vector2(340,20))
	header_car_name = _center_label(frame,"CURRENT VEHICLE",16,INK,Vector2(465,23),Vector2(420,38))
	_make_button(frame,"CLOSE  ✕",Vector2(1014,23),Vector2(128,38),close_menu)
	_label(frame,"BLACK MARKET",11,ORANGE,Vector2(39,77),Vector2(200,18))
	for i in Parts.BLACK_MARKET_SLOTS.size():
		var slot: String = Parts.BLACK_MARKET_SLOTS[i]
		var market_button := _make_button(frame,slot.to_upper(),Vector2(39+i*279,98),Vector2(266,38),_open_slot.bind(slot))
		market_button.name = "BlackMarket_"+slot
		market_button.add_theme_font_size_override("font_size",14)
		market_button.icon = _part_icon(slot)
		market_button.add_theme_constant_override("icon_max_width",24)
	_accent_line(frame,PackedVector2Array([Vector2(35,146),Vector2(1145,146)]),Color("#333b43"))
	for side in 2:
		var arc := PackedVector2Array()
		var center := Vector2(590,350)
		for step in 33:
			var angle := deg_to_rad(145.0+70.0*float(step)/32.0) if side == 0 else deg_to_rad(-35.0+70.0*float(step)/32.0)
			arc.append(center+Vector2(cos(angle)*139.0,sin(angle)*164.0))
		_accent_line(frame,arc,Color("#d91c32"),2.0)
	for index in 3:
		var row_y := 166.0 + float(index)*133.0
		for side in 2:
			var from_x := 380.0 if side == 0 else 800.0
			var to_x := 490.0 if side == 0 else 690.0
			var offset := 0.0 if index == 1 else (13.0 if index == 0 else -13.0)
			var link := Line2D.new()
			link.name = "PartConnector_%d_%d" % [side,index]
			link.points = PackedVector2Array([Vector2(from_x,row_y+53),Vector2(430 if side==0 else 750,row_y+53),Vector2(450 if side==0 else 730,row_y+53+offset),Vector2(to_x,row_y+53+offset)])
			link.default_color = Color("#b5bec7")
			link.width = 1.5
			link.antialiased = true
			frame.add_child(link)
			var dot := Panel.new()
			dot.position = Vector2(to_x-4,row_y+49+offset)
			dot.size = Vector2(8,8)
			var dot_style := _panel_style(ORANGE,Color.WHITE,1,8)
			dot_style.shadow_color = Color(1,0.05,0.12,0.65)
			dot_style.shadow_size = 5
			dot.add_theme_stylebox_override("panel",dot_style)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.add_child(dot)
	car_preview = TextureRect.new()
	car_preview.name = "EquippedCarPreview"
	car_preview.position = Vector2(493,151)
	car_preview.size = Vector2(194,214)
	car_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	car_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	car_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(car_preview)
	current_performance=StatPanel.new()
	current_performance.configure(true,true)
	frame.add_child(current_performance)
	current_performance.position=Vector2(487,372)
	current_performance.size=Vector2(206,145)
	for i in QUICK_SLOTS.size():
		var slot := str(QUICK_SLOTS[i])
		var side := 0 if i < 3 else 1
		var row := i if side == 0 else i-3
		var x := 38.0 if side == 0 else 800.0
		var y := 166.0+float(row)*133.0
		var slot_button := _make_button(frame,"",Vector2(x,y),Vector2(342,108),_open_slot.bind(slot))
		slot_button.name = "QuickSlot_"+slot.capitalize()
		slot_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		slot_button.add_theme_font_size_override("font_size",16)
		slot_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		slot_buttons[slot] = slot_button
		_tile_icon(slot_button,slot,Vector2(11,8),92)
		_label(slot_button,str(SLOT_NAMES[slot]),19,INK,Vector2(116,16),Vector2(202,30))
		var badge_panel := Panel.new()
		badge_panel.position = Vector2(113,49)
		badge_panel.size = Vector2(195,43)
		badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_panel.add_theme_stylebox_override("panel",_panel_style(Color("#25282d"),Color("#424850"),1,3))
		slot_button.add_child(badge_panel)
		var caption := _center_label(slot_button,"STOCK",12,SUBTLE,Vector2(118,50),Vector2(185,40))
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caption.clip_text = false
		caption.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		slot_captions[slot] = caption
		_center_label(slot_button,"›",26,INK,Vector2(311,25),Vector2(25,42))
		_label(slot_button,"///",16,ORANGE,Vector2(303,87),Vector2(37,18))
		var bar := ColorRect.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.position = Vector2(116,99)
		bar.size = Vector2(0,3)
		bar.color = ORANGE
		slot_button.add_child(bar)
		slot_bars[slot] = bar
	# Explicit horizontal links cross the car, not the Black Market header.
	for row in 3:
		var left: Button = slot_buttons[QUICK_SLOTS[row]]
		var right: Button = slot_buttons[QUICK_SLOTS[row+3]]
		left.focus_neighbor_right = left.get_path_to(right)
		right.focus_neighbor_left = right.get_path_to(left)
		if row > 0:
			left.focus_neighbor_top = left.get_path_to(slot_buttons[QUICK_SLOTS[row-1]])
			right.focus_neighbor_top = right.get_path_to(slot_buttons[QUICK_SLOTS[row+2]])
		if row < 2:
			left.focus_neighbor_bottom = left.get_path_to(slot_buttons[QUICK_SLOTS[row+1]])
			right.focus_neighbor_bottom = right.get_path_to(slot_buttons[QUICK_SLOTS[row+4]])
	car_name = _center_label(frame,"CURRENT VEHICLE",16,INK,Vector2(415,552),Vector2(350,32))
	_accent_line(frame,PackedVector2Array([Vector2(35,594),Vector2(1145,594)]),UPGRADE_EDGE)
	feedback = _label(frame,"SELECT A SLOT TO SWAP INSTALLED PARTS",12,SUBTLE,Vector2(48,605),Vector2(860,43))
	_make_button(frame,"ESC / U  CLOSE",Vector2(955,607),Vector2(186,37),close_menu)
	_build_picker()
	locker_link=_make_button(picker,"BUILDS",Vector2(880,9),Vector2(164,34),_open_locker)
	locker_link.add_theme_font_size_override("font_size",14)
	inventory_summary.position.x=550
	inventory_summary.size.x=320
	picker_title.add_theme_font_size_override("font_size",20)
	_build_locker()


func _build_picker() -> void:
	picker = Panel.new()
	picker.name = "PartPicker"
	picker.position = Vector2.ZERO
	picker.size = DESIGN
	picker.add_theme_stylebox_override("panel",_panel_style(Color("#0b0e15"),INVENTORY_ACCENT,1,6))
	frame.add_child(picker)
	picker_title = _label(picker,"INVENTORY / OWNED PARTS",25,INK,Vector2(15,6),Vector2(680,40))
	inventory_summary = _label(picker,"",14,Color("#46d9f5"),Vector2(704,10),Vector2(316,32))
	_make_button(picker,"CLOSE",Vector2(1054,9),Vector2(112,34),close_menu)
	inventory_search = LineEdit.new()
	inventory_search.name="InventorySearch"
	inventory_search.placeholder_text="Search parts..."
	inventory_search.position=Vector2(154,53)
	inventory_search.size=Vector2(218,32)
	inventory_search.text_changed.connect(_search_inventory)
	picker.add_child(inventory_search)
	inventory_sort = OptionButton.new()
	inventory_sort.name="InventorySort"
	inventory_sort.position=Vector2(380,53)
	inventory_sort.size=Vector2(142,32)
	for title in ["RARITY","NEWEST","NAME","ROAD RATING","VALUE","ITEM LEVEL"]:
		inventory_sort.add_item(title)
	inventory_sort.item_selected.connect(_filter_rarity)
	picker.add_child(inventory_sort)
	rarity_filter = OptionButton.new()
	rarity_filter.name="RarityFilter"
	rarity_filter.position=Vector2(530,53)
	rarity_filter.size=Vector2(144,32)
	rarity_filter.add_item("ALL RARITIES")
	for rarity in Parts.RARITIES:
		rarity_filter.add_item(str(rarity).to_upper())
	rarity_filter.item_selected.connect(_filter_rarity)
	picker.add_child(rarity_filter)
	inventory_locked=CheckButton.new()
	inventory_locked.name="LockedOnly"
	inventory_locked.text="LOCKED"
	inventory_locked.position=Vector2(682,53)
	inventory_locked.size=Vector2(121,32)
	inventory_locked.add_theme_font_size_override("font_size",12)
	inventory_locked.toggled.connect(_filter_locked)
	picker.add_child(inventory_locked)
	inventory_view=OptionButton.new()
	inventory_view.position=Vector2(802,53)
	inventory_view.size=Vector2(126,32)
	inventory_view.fit_to_longest_item=false
	for choice in ["ALL PARTS","CAN EQUIP","FAVORITES","SELLABLE","RECENT","EQUIPPED"]:
		inventory_view.add_item(choice)
	inventory_view.item_selected.connect(_filter_rarity)
	inventory_view.add_theme_font_size_override("font_size",12)
	picker.add_child(inventory_view)
	catalog_toggle = _make_button(picker,"CATALOG",Vector2(936,53),Vector2(118,32),_toggle_catalog)
	catalog_toggle.add_theme_font_size_override("font_size",12)
	_make_button(picker,"BUILD",Vector2(1060,53),Vector2(106,32),_controller_close_picker)
	_label(picker,"PARTS",13,SUBTLE,Vector2(12,55),Vector2(135,30))
	for i in QUICK_SLOTS.size():
		var slot := str(QUICK_SLOTS[i])
		var category := _make_button(picker,str(SLOT_NAMES[slot]),Vector2(10,94+i*64),Vector2(136,58),_open_slot.bind(slot))
		category.name="InventoryCategory_"+slot
		category.add_theme_font_size_override("font_size",13)
		category.icon=_part_icon(slot)
		category.add_theme_constant_override("icon_max_width",26)
		inventory_categories[slot]=category
	_label(picker,"BLACK MARKET",11,SUBTLE,Vector2(10,482),Vector2(136,20))
	for i in Parts.BLACK_MARKET_SLOTS.size():
		var slot := str(Parts.BLACK_MARKET_SLOTS[i])
		var category := _make_button(picker,slot.to_upper(),Vector2(10,506+i*28),Vector2(136,26),_open_slot.bind(slot))
		category.add_theme_font_size_override("font_size",11)
		inventory_categories[slot]=category
	picker_status = _label(picker,"",13,SUBTLE,Vector2(154,86),Vector2(674,29))
	var scroll := ScrollContainer.new()
	scroll.name = "OwnedPartScroll"
	scroll.position=Vector2(154,118)
	scroll.size=Vector2(674,456)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	picker.add_child(scroll)
	picker_parts=GridContainer.new()
	picker_parts.columns=3
	picker_parts.name="OwnedParts"
	picker_parts.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	picker_parts.add_theme_constant_override("h_separation",8)
	picker_parts.add_theme_constant_override("v_separation",8)
	scroll.add_child(picker_parts)
	page_back=_make_button(picker,"‹ PREV",Vector2(154,578),Vector2(100,30),_inventory_step.bind(-1))
	page_text=_center_label(picker,"",12,SUBTLE,Vector2(262,578),Vector2(190,30))
	favorite_button=_make_button(picker,"FAVORITE",Vector2(456,578),Vector2(117,30),_favorite)
	batch_button=_make_button(picker,"MARK",Vector2(579,578),Vector2(139,30),_mark)
	for action in [favorite_button,batch_button]:action.add_theme_font_size_override("font_size",12)
	confirmation=ConfirmationDialog.new()
	confirmation.title="Sell selected parts?"
	confirmation.ok_button_text="Sell"
	confirmation.confirmed.connect(_confirm_sale)
	confirmation.canceled.connect(func():pending_sale.clear())
	picker.add_child(confirmation)
	page_next=_make_button(picker,"NEXT ›",Vector2(724,578),Vector2(104,30),_inventory_step.bind(1))
	_build_comparison_panel()
	inventory_equip=_make_button(picker,"EQUIP",Vector2(154,616),Vector2(154,34),_equip_preview)
	inventory_equip.add_theme_stylebox_override("normal",_panel_style(Color("#c4a700"),Color("#ffe14d"),2,5))
	inventory_equip.add_theme_color_override("font_color",Color("#101317"))
	part_lock=_make_button(picker,"LOCK",Vector2(316,616),Vector2(112,34),_toggle_part_lock)
	duplicate_sell=_make_button(picker,"SELL PART",Vector2(436,616),Vector2(194,34),_sell_previewed_duplicate)
	picker_remove=_make_button(picker,"UNEQUIP",Vector2(638,616),Vector2(190,34),_unequip_selected)
	inventory_feedback=_label(picker,"",12,SUBTLE,Vector2(850,616),Vector2(316,34))
	inventory_equip.disabled=true
	part_lock.disabled=true
	duplicate_sell.disabled=true
	picker.visible=false


func _build_comparison_panel() -> void:
	comparison_panel=Panel.new()
	comparison_panel.name="PerformanceComparison"
	comparison_panel.position=Vector2(840,94)
	comparison_panel.size=Vector2(326,514)
	comparison_panel.add_theme_stylebox_override("panel",_panel_style(UPGRADE_PANEL,INVENTORY_ACCENT,1,7))
	picker.add_child(comparison_panel)
	comparison_title=_label(comparison_panel,"SELECT A PART",20,INK,Vector2(12,6),Vector2(302,31))
	comparison_rarity=_label(comparison_panel,"",13,SUBTLE,Vector2(12,38),Vector2(302,22))
	comparison_art=TextureRect.new()
	comparison_art.position=Vector2(12,62)
	comparison_art.size=Vector2(96,96)
	comparison_art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	comparison_art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	comparison_art.mouse_filter=Control.MOUSE_FILTER_IGNORE
	comparison_panel.add_child(comparison_art)
	comparison_role=_label(comparison_panel,"",12,SUBTLE,Vector2(116,62),Vector2(198,96))
	comparison_role.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_label(comparison_panel,"AFFECTED STATS  /  CURRENT → SELECTED",12,INK,Vector2(12,159),Vector2(302,20))
	comparison_changes=Control.new()
	comparison_changes.name="ChangedStats"
	comparison_changes.position=Vector2(12,181)
	comparison_changes.size=Vector2(302,283)
	comparison_panel.add_child(comparison_changes)
	comparison_empty=_label(comparison_changes,"SELECT A PART",15,SUBTLE,Vector2(0,12),Vector2(302,45))
	comparison_empty.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	comparison_dyno_panel=Control.new()
	comparison_dyno_panel.name="OptionalDyno"
	comparison_dyno_panel.position=Vector2(12,181)
	comparison_dyno_panel.size=Vector2(302,283)
	comparison_panel.add_child(comparison_dyno_panel)
	_label(comparison_dyno_panel,"MODELED DYNO  /  CURRENT vs SELECTED",12,INK,Vector2(0,0),Vector2(302,21))
	comparison_axes.append(_label(comparison_dyno_panel,"POWER / HP",10,SUBTLE,Vector2(0,30),Vector2(302,17)))
	comparison_axes.append(_label(comparison_dyno_panel,"TORQUE / NM",10,SUBTLE,Vector2(0,155),Vector2(302,17)))
	for y in [48.0,173.0]:
		var backdrop := ColorRect.new()
		backdrop.position=Vector2(0,y)
		backdrop.size=Vector2(302,88)
		backdrop.color=Color(.04,.05,.07,.9)
		backdrop.mouse_filter=Control.MOUSE_FILTER_IGNORE
		comparison_dyno_panel.add_child(backdrop)
		for color in [SUBTLE,INVENTORY_ACCENT]:
			var graph := Line2D.new()
			graph.width=2.0
			graph.antialiased=true
			graph.default_color=color
			comparison_dyno_panel.add_child(graph)
			comparison_graphs.append(graph)
	comparison_dyno_panel.hide()
	comparison_dyno_toggle=_make_button(comparison_panel,"VIEW DYNO",Vector2(12,474),Vector2(302,29),_toggle_comparison_dyno)
	comparison_dyno_toggle.name="ViewDyno"
	comparison_dyno_toggle.add_theme_font_size_override("font_size",12)

func _toggle_comparison_dyno()->void:
	var show_dyno:=not comparison_dyno_panel.visible
	comparison_dyno_panel.visible=show_dyno
	comparison_changes.visible=not show_dyno
	comparison_dyno_toggle.text="BACK TO CHANGES" if show_dyno else "VIEW DYNO"

func _present_changed_stats(rows:Array[Dictionary],has_part:bool)->void:
	for child in comparison_changes.get_children():
		if child!=comparison_empty:
			comparison_changes.remove_child(child)
			child.queue_free()
	comparison_change_labels.clear()
	comparison_rating_labels.clear()
	comparison_change_rows=rows
	comparison_empty.text="NO PERFORMANCE CHANGE" if has_part else "SELECT A PART TO COMPARE"
	comparison_empty.visible=rows.is_empty()
	comparison_dyno_panel.hide()
	comparison_changes.show()
	comparison_dyno_toggle.text="VIEW DYNO"
	comparison_dyno_toggle.visible=has_part and rows.any(func(r:Dictionary)->bool:return r.key in ["engine_power_kw","engine_torque_nm","redline_rpm"])
	# Two compact columns; all changed values are visible together, with no
	# scroll region. Larger replacements use the available vertical space.
	var count:=rows.size()
	var columns:=1 if count<=4 else 2
	var height:=minf(47.0,279.0/maxf(1.0,ceilf(float(count)/columns)))
	var width:=302.0/columns
	for i in count:
		var row:=rows[i]
		var x:=width*(i%columns);var y:=height*floori(float(i)/columns)
		var caption:=_label(comparison_changes,str(row.label),12 if height>=40 else 11,SUBTLE,Vector2(x+2,y),Vector2(width-7,height*.42))
		caption.name="ChangedCaption_"+str(row.key)
		var color:=Color("#43c98c") if row.direction>0 else Color("#ff626b") if row.direction<0 else INK
		var field:=_label(comparison_changes,"%s → %s"%[row.before,row.after],15 if height>=40 else 13 if height>=31 else 11,color,Vector2(x+2,y+height*.42),Vector2(width-7,height*.58))
		if row.key=="boost_type":
			# Long categorical values must remain legible in the compact two-column grid.
			var size:=field.get_theme_font_size("font_size")
			var font:=field.get_theme_font("font")
			while size>10 and font.get_string_size(field.text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width-7:
				size-=1
			field.add_theme_font_size_override("font_size",size)
		field.name="ChangedValue_"+str(row.key)
		field.tooltip_text="%s: %s → %s"%[row.label,row.before,row.after]
		comparison_change_labels[row.key]=field
		if row.rating:comparison_rating_labels[row.key]=field

func _candidate_config(template: Dictionary) -> VehicleConfig:
	var car_id := str(economy.active_id)
	var candidate := Catalog.make_configuration(Catalog.find_by_id(car_id))
	var parts: Array[Dictionary] = []
	for slot in Parts.all_slots():
		var equipped := template if str(template.get("slot",""))==str(slot) else _part_in_slot(str(slot))
		if not equipped.is_empty():
			parts.append(equipped)
	Parts.apply_to_config(candidate,parts)
	return candidate


func _show_comparison(template: Dictionary) -> void:
	if not is_instance_valid(comparison_panel) or not is_instance_valid(economy):
		return
	var car_id := str(economy.active_id)
	var current := Catalog.make_configuration(Catalog.find_by_id(car_id))
	economy.apply_car_upgrades(current,car_id)
	var compatible:=Parts.compatible_with_vehicle(template,Catalog.find_by_id(car_id))
	var candidate := _candidate_config(template) if compatible else current
	comparison_template_id=str(template.get("id",""))
	comparison_item_uid=str(template.get("item_uid",""))
	favorite_button.disabled=comparison_item_uid.is_empty()
	favorite_button.text="UNFAVORITE" if template.get("favorite",false) else "FAVORITE"
	batch_button.text="UNMARK" if marked.has(comparison_item_uid) else "MARK TO SELL"
	batch_button.disabled=economy.part_sale_price(comparison_item_uid)==0 and not marked.has(comparison_item_uid)
	part_lock.disabled = comparison_item_uid.is_empty()
	part_lock.text = "UNLOCK" if bool(template.get("locked",false)) else "LOCK"
	comparison_title.text=str(template.get("name","SELECT A PART"))
	var rarity := str(template.get("rarity",""))
	var tint := Parts.rarity_color(rarity)
	comparison_rarity.text=rarity.to_upper()+"  ·  "+str(template.get("item_uid","CATALOG")) if not template.is_empty() else ""
	comparison_rarity.add_theme_color_override("font_color",tint)
	comparison_panel.add_theme_stylebox_override("panel",_panel_style(UPGRADE_PANEL,tint,1,7))
	comparison_art.texture=_part_icon(_part_art_slot(template)) if not template.is_empty() else null
	comparison_role.text=str(template.get("role","Choose an owned part to compare it against your current vehicle."))
	var online: bool=is_instance_valid(online_session) and bool(online_session.active)
	inventory_equip.disabled=(online and not vehicle.garage_ghost) or comparison_item_uid.is_empty() or economy.can_install_part(car_id,comparison_item_uid)!="ready" or economy.equipped_uid(car_id,selected_slot)==comparison_item_uid or (selected_slot in Parts.BLACK_MARKET_SLOTS and not _market_service_allowed())
	var sale_uid := _sale_candidate()
	duplicate_sell.disabled=sale_uid.is_empty()
	duplicate_sell.text="SELL PART" if sale_uid.is_empty() else "SELL PART / "+Ownership.dollars(economy.part_sale_price(sale_uid))
	if sale_uid.is_empty() and not comparison_item_uid.is_empty():
		var installed_car:=economy.equipped_by(comparison_item_uid)
		if not installed_car.is_empty():
			duplicate_sell.text="UNEQUIP FIRST"
			duplicate_sell.tooltip_text="Installed on "+str(Catalog.find_by_id(installed_car).get("name",installed_car))+". Remove it from that car before selling."
		elif bool(template.get("locked",false)) or bool(template.get("favorite",false)):
			duplicate_sell.text="PROTECTED"
			duplicate_sell.tooltip_text="Unlock and unfavorite this item before selling."
		else:duplicate_sell.tooltip_text="Select an owned part to sell."
	else:duplicate_sell.tooltip_text="Confirm sale of this specific part UID."
	if not marked.is_empty():
		var quote:=economy.sale_quote(marked.keys())
		duplicate_sell.disabled=quote==0
		duplicate_sell.text="SELL %d / %s"%[marked.size(),Ownership.dollars(quote)] if quote>0 else "CHECK SELECTION"
	var a:=Parts.rating(current)
	var b:=Parts.rating(candidate)
	comparison_title.tooltip_text=str(template.get("role",""))
	if not comparison_item_uid.is_empty():
		var stamp:=int(template.get("acquired",0))
		var date:=Time.get_date_string_from_unix_time(stamp) if stamp>0 else "Legacy"
		comparison_role.text="%s  •  %s\n%s   /   %s"%[str(template.get("source","legacy")).capitalize(),date,Ownership.dollars(Parts.value(template)),"LV %d"%int(template.get("earned_level",1))]
		if a.score!=b.score or a["class"]!=b["class"]:comparison_role.text+="\nRoad   %s %d → %s %d"%[a["class"],a.score,b["class"],b.score]
		comparison_role.tooltip_text=comparison_title.tooltip_text
	if not compatible:
		comparison_role.text="INCOMPATIBLE: engine-driven superchargers require a combustion engine."
	var affected:Array[Dictionary]=[]
	if not template.is_empty():affected=UpgradePreview.changed_rows(current,candidate)
	_present_changed_stats(affected,not template.is_empty())
	var before := Parts.dyno(current)
	var after := Parts.dyno(candidate)
	var rpm_low := minf(current.idle_rpm,candidate.idle_rpm)
	var rpm_high := maxf(current.redline_rpm,candidate.redline_rpm)
	for metric in 2:
		var field := "power_kw" if metric==0 else "torque_nm"
		var peak := maxf(float(before.peak_kw),float(after.peak_kw)) if metric==0 else maxf(float(before.peak_nm),float(after.peak_nm))
		comparison_axes[metric].text="%s  0–%.0f %s / %.0f–%.0f RPM" % ["POWER" if metric==0 else "TORQUE",peak*1.341022 if metric==0 else peak,"HP" if metric==0 else "NM",rpm_low,rpm_high]
		for series in 2:
			var values: PackedFloat32Array = before[field] if series==0 else after[field]
			var rpms: PackedFloat32Array = before.rpm if series==0 else after.rpm
			var points := PackedVector2Array()
			for i in values.size():
				points.append(Vector2(302.0*(float(rpms[i])-rpm_low)/maxf(1.0,rpm_high-rpm_low),(136.0 if metric==0 else 261.0)-84.0*float(values[i])/maxf(1.0,peak)))
			comparison_graphs[metric*2+series].points=points


func _toggle_part_lock() -> void:
	marked.erase(comparison_item_uid)
	if comparison_item_uid.is_empty():
		return
	var uid := comparison_item_uid
	var item := economy.get_upgrade_item(uid)
	if item.is_empty():
		return
	var result := economy.set_part_locked(uid,not bool(item.get("locked",false)))
	if result=="locked":marked.erase(uid)
	last_result = result.to_upper().replace("_"," ")
	refresh()
	_show_comparison(Parts.resolve_item(economy.get_upgrade_item(uid)))


func _sale_candidate() -> String:
	if not is_instance_valid(economy):
		return ""
	if not comparison_item_uid.is_empty() and economy.part_sale_price(comparison_item_uid)>0:
		return comparison_item_uid
	return ""


func _favorite() -> void:
	if not economy.toggle_favorite(comparison_item_uid):last_result="SAVE FAILED"
	marked.erase(comparison_item_uid)
	_refresh_picker()

func _mark() -> void:
	if marked.has(comparison_item_uid):marked.erase(comparison_item_uid)
	elif economy.part_sale_price(comparison_item_uid)>0:marked[comparison_item_uid]=true
	_refresh_picker()

func _sale_allowed(ids:Array)->bool:
	for uid in ids:
		var item:=economy.get_upgrade_item(str(uid))
		if item.is_empty():return false
		if Parts.is_black_market(Parts.get_part(str(item.template))) and not _market_service_allowed():return false
	return true

func _confirm_sale() -> void:
	var price:=economy.sale_quote(pending_sale)
	var result:="not_sellable"
	if price>0 and _sale_allowed(pending_sale):result=economy.sell_parts(pending_sale)
	last_result=("SOLD %d  /  +%s"%[pending_sale.size(),Ownership.dollars(price)]) if result=="sold" else result.to_upper().replace("_"," ")
	pending_sale.clear()
	marked.clear()
	refresh()

func _sell_previewed_duplicate() -> void:
	pending_sale=marked.keys() if not marked.is_empty() else [_sale_candidate()]
	if pending_sale.size()==1 and str(pending_sale[0]).is_empty():
		pending_sale.clear()
		return
	var total:=economy.sale_quote(pending_sale)
	if total<=0 or not _sale_allowed(pending_sale):
		last_result="UNEQUIP / UNLOCK FIRST, OR STOP IN FREE ROAM"
		pending_sale.clear()
		refresh()
		return
	var selected:Dictionary=economy.get_upgrade_item(str(pending_sale[0]))
	var part:=Parts.get_part(str(selected.get("template","")))
	confirmation.dialog_text=("Sell "+str(part.get("name","part"))+" ("+str(pending_sale[0])+")" if pending_sale.size()==1 else "Sell %d selected parts"%pending_sale.size())+" for "+Ownership.dollars(total)+"? This cannot be undone."
	confirmation.popup_centered()

func _connect_comparison(button: Button,template: Dictionary) -> void:
	# Mouse clicks select the item; gamepad focus previews it. Neither equips.
	button.focus_entered.connect(_show_comparison.bind(template))
	button.pressed.connect(_show_comparison.bind(template))
	if button.disabled:
		button.mouse_entered.connect(_show_comparison.bind(template))


func _equip_preview() -> void:
	if not inventory_equip.disabled and not comparison_item_uid.is_empty():
		_install_uid(comparison_item_uid)


func _resize() -> void:
	if not is_instance_valid(frame):
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var zoom := minf((viewport_size.x-18.0)/DESIGN.x,
		(viewport_size.y-18.0)/DESIGN.y)
	zoom = clampf(zoom,0.30,1.12)
	frame.scale = Vector2.ONE*zoom
	frame.position = (viewport_size-DESIGN*zoom)*0.5
	# Use the gap to the right of the garage shortcut on desktop; on
	# small/mobile viewports put the action below the normal HUD row.
	launch_button.position = Vector2(760,25) if viewport_size.x>=1180 else \
		Vector2(maxf(12.0,viewport_size.x-207.0),85.0)
	launch_button.visible = not overlay.visible and is_instance_valid(economy)


func open_menu() -> void:
	if not is_instance_valid(economy) or not is_instance_valid(vehicle):
		return
	if overlay.visible or get_tree().paused:
		return
	if get_node("/root/MenuNavigation").blocks_driving():return
	if is_instance_valid(online_session) and online_session.active:
		_prior_external_input=vehicle.external_input
		_online_input_lock=true
		vehicle.external_input=true
		vehicle.command=Vector4.ZERO
		vehicle.nitrous_requested=false
	else:
		_owns_pause = true
		get_tree().paused = true
	overlay.visible = true
	launch_button.visible = false
	last_result = ""
	_close_picker()
	show_catalog=false
	_open_slot("engine")
	_resize()


func close_menu() -> void:
	if not overlay.visible:
		return
	_close_picker()
	locker.hide()
	overlay.visible = false
	get_viewport().gui_release_focus()
	if _owns_pause:
		get_tree().paused = false
	_owns_pause = false
	if _online_input_lock:
		_online_input_lock=false
		if is_instance_valid(vehicle):vehicle.external_input=_prior_external_input
	_resize()
	if is_instance_valid(pause_menu):pause_menu.call("return_from_garage_submenu")


func _unhandled_input(event: InputEvent) -> void:
	var close := event.is_action_pressed("pause") or (
		event is InputEventKey and (event as InputEventKey).pressed and
		((event as InputEventKey).keycode == KEY_ESCAPE or
		(event as InputEventKey).physical_keycode == KEY_ESCAPE))
	var toggle := event.is_action_pressed("upgrades")
	if overlay.visible and (close or toggle):
		close_menu()
		get_viewport().set_input_as_handled()
	elif toggle and not get_tree().paused:
		open_menu()
		get_viewport().set_input_as_handled()


func _process(_dt: float) -> void:
	# The shortcut belongs to free-roam gameplay, not above the existing
	# garage, pause/settings, dealership or other modal menus.
	if not overlay.visible and is_instance_valid(launch_button):
		launch_button.visible = not get_tree().paused and is_instance_valid(economy)
	if overlay.visible and is_instance_valid(economy) and \
			last_car_id != str(economy.active_id):
		refresh()


func _part_in_slot(slot: String) -> Dictionary:
	var uid := economy.equipped_uid(str(economy.active_id),slot)
	if uid.is_empty():
		return {}
	return Parts.resolve_item(economy.get_upgrade_item(uid))


func _load_car_preview() -> void:
	if not is_instance_valid(vehicle):
		return
	var sprite := vehicle.get_node_or_null("Art/Sprite") as Sprite2D
	if not is_instance_valid(sprite) or sprite.texture == null:
		return
	var pixels := sprite.texture.get_image()
	if pixels == null or pixels.is_empty():
		return
	var bounds: Rect2i = Catalog.alpha_bounds(pixels)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var cropped := pixels.get_region(bounds)
	if absf(wrapf(sprite.rotation,-PI,PI))>PI*0.5:
		cropped.rotate_180()
	var ratio := minf(225.0/float(cropped.get_width()),
		403.0/float(cropped.get_height()))
	cropped.resize(maxi(1,roundi(float(cropped.get_width())*ratio)),
		maxi(1,roundi(float(cropped.get_height())*ratio)),
		Image.INTERPOLATE_LANCZOS)
	car_preview.texture = ImageTexture.create_from_image(cropped)


func refresh() -> void:
	if not is_instance_valid(economy) or slot_buttons.is_empty():
		return
	var entry := Catalog.find_by_id(str(economy.active_id))
	if entry.is_empty():
		return
	if last_car_id != str(economy.active_id):
		last_car_id = str(economy.active_id)
		_load_car_preview()
	car_preview.material=preload("res://scripts/visual/motor_finish.gd").finish(economy.paint_index(economy.active_id),true)
	car_name.text = "%s   /   CAR LV %d" % [
		str(entry.get("display_name","CAR")).to_upper(),economy.active_car_level()]
	header_car_name.text = car_name.text
	var fitted:=Catalog.make_configuration(entry)
	economy.apply_car_upgrades(fitted,str(entry.id))
	current_performance.show_stats(PerformanceStats.measure(fitted),"FITTED")
	for market_slot in Parts.BLACK_MARKET_SLOTS:
		var market_button := frame.get_node_or_null("BlackMarket_"+str(market_slot)) as Button
		if is_instance_valid(market_button):
			_style_button(market_button,selected_slot==market_slot and picker.visible)
	for slot in QUICK_SLOTS:
		var part := _part_in_slot(slot)
		var caption := "STOCK" if part.is_empty() else str(part.get("name","UPGRADE"))
		var title := str(SLOT_NAMES[slot])
		var button: Button = slot_buttons[slot]
		var caption_label: Label = slot_captions[slot]
		caption_label.text = caption
		button.tooltip_text = "%s — %s\nClick to browse and swap owned parts." % [
			title,caption]
		_style_button(button,slot==selected_slot and overlay.visible)
		var bar: ColorRect = slot_bars[slot]
		bar.size.x = 0.0 if part.is_empty() else \
			25.0+float(Parts.RARITIES.find(str(part.rarity)))*23.0
		bar.color = Parts.rarity_color(str(part.get("rarity","Common")))
	feedback.text = last_result if not last_result.is_empty() else \
		"SELECT A SLOT  ·  EQUIP OWNED PARTS WITHOUT RETURNING TO THE GARAGE"
	if picker.visible:
		_refresh_picker()


func _open_slot(slot: String) -> void:
	if not QUICK_SLOTS.has(slot) and not Parts.BLACK_MARKET_SLOTS.has(slot):
		return
	selected_slot = slot
	marked.clear()
	inventory_view.select(0)
	inventory_page=0
	comparison_item_uid=""
	inventory_search.text=""
	rarity_filter.select(0)
	picker.visible = true
	refresh()


func _controller_close_picker() -> void:
	_close_picker()
	var selected: Button=slot_buttons.get(selected_slot) as Button
	if not is_instance_valid(selected):selected=frame.get_node_or_null("BlackMarket_"+selected_slot) as Button
	if is_instance_valid(selected):selected.grab_focus()

func _close_picker() -> void:
	if is_instance_valid(picker):
		picker.visible = false


func _filter_rarity(_index: int) -> void:
	inventory_page=0
	_refresh_picker()


func _search_inventory(_query: String) -> void:
	inventory_page=0
	_refresh_picker()


func _filter_locked(_locked: bool) -> void:
	inventory_page=0
	_refresh_picker()


func _inventory_step(delta: int) -> void:
	inventory_page=maxi(0,inventory_page+delta)
	_refresh_picker()
	var scroll := picker_parts.get_parent() as ScrollContainer
	scroll.scroll_vertical=0


func _toggle_catalog() -> void:
	show_catalog = not show_catalog
	inventory_page=0
	_refresh_picker()


func _inventory_matches(part: Dictionary) -> bool:
	var query := inventory_search.text.strip_edges().to_lower()
	return query.is_empty() or query in (str(part.get("name",""))+" "+str(part.get("item_uid",""))+" "+str(part.get("specialty",""))+" "+Parts.summary(part)).to_lower()


func _refresh_picker() -> void:
	var car_id := str(economy.active_id)
	var part := _part_in_slot(selected_slot)
	var market := selected_slot in Parts.BLACK_MARKET_SLOTS
	var previous_uid := comparison_item_uid
	picker_title.text = "STREETBOUND / "+("BLACK MARKET" if market else "INVENTORY")
	locker_link.text="BUILDS  /  INBOX %d"%economy.inbox.count
	inventory_summary.text="%d of 2500 parts"%economy.upgrade_inventory.size()
	if not economy.reserve.is_empty():inventory_summary.text="FULL · %d / 256 held · sell parts"%economy.reserve.size()
	catalog_toggle.visible=not market
	rarity_filter.visible=not market
	inventory_locked.visible=not market
	inventory_sort.visible=not market
	inventory_view.visible=not market
	var shared:bool=is_instance_valid(online_session) and online_session.active
	catalog_toggle.text="INVENTORY" if show_catalog else "CATALOG"
	picker_status.text=("%s / "%str(SLOT_NAMES.get(selected_slot,selected_slot.to_upper())))+("CATALOG" if show_catalog and not market else "OWNED PARTS")+"  ·  EQUIPPED: "+("STOCK" if part.is_empty() else str(part.name))
	picker_title.text += " / OWNED PARTS" if not show_catalog and not market else ""
	picker_remove.disabled=economy.equipped_uid(car_id,selected_slot).is_empty() or (market and not _market_service_allowed()) or (is_instance_valid(online_session) and bool(online_session.active) and not vehicle.garage_ghost)
	inventory_feedback.text=last_result if not shared or not last_result.is_empty() else "ONLINE  /  ROLLED PARTS • PARK TO EQUIP"
	var counts: Dictionary={}
	var by_template: Dictionary={}
	for item in economy.upgrade_inventory:
		var template_id := str(item.get("template",""))
		var base := Parts.get_part(template_id)
		var slot := str(base.get("slot",""))
		counts[slot]=int(counts.get(slot,0))+1
		if not by_template.has(template_id):
			by_template[template_id]=[]
		by_template[template_id].append(item)
	for slot in inventory_categories:
		var category: Button=inventory_categories[slot]
		var caption:=str(SLOT_NAMES.get(slot,slot.to_upper()))
		category.tooltip_text=caption
		if slot=="transmission":caption="GEARS"
		if slot=="suspension":caption="SUSP."
		category.text="%s (%d)"%[caption,int(counts.get(slot,0))]
		_style_button(category,slot==selected_slot)
		if slot==selected_slot:
			category.add_theme_stylebox_override("normal",_panel_style(Color("#311946"),INVENTORY_ACCENT,2,5))
	for child in picker_parts.get_children():
		picker_parts.remove_child(child)
		child.queue_free()
	var entries: Array[Dictionary]=[]
	for template in Parts.in_slot(selected_slot):
		if not market and rarity_filter.selected>0 and str(template.rarity)!=str(Parts.RARITIES[rarity_filter.selected-1]):
			continue
		var owned_items: Array=by_template.get(str(template.id),[])
		if market or (show_catalog and inventory_view.selected==0 and owned_items.is_empty()):
			if _inventory_matches(template) and (market or not inventory_locked.button_pressed):
				entries.append({"part":template,"uid":"","number":0})
		for item in owned_items:
			var resolved := Parts.resolve_item(item)
			if not market and inventory_locked.button_pressed and not bool(resolved.get("locked",false)):
				continue
			if not _inventory_matches(resolved):continue
			var number:=int(str(item.uid).trim_prefix("up-"))
			if not market:
				match inventory_view.selected:
					1:
						if economy.can_install_part(car_id,item.uid)!="ready":continue
					2:
						if not item.get("favorite",false):continue
					3:
						if economy.part_sale_price(item.uid)<=0:continue
					4:
						if number<economy.next_part_uid-10:continue
					5:
						if economy.equipped_by(item.uid).is_empty():continue
			var rank:=0
			if inventory_sort.selected==3 and not market:rank=int(Parts.rating(_candidate_config(resolved)).score)
			entries.append({"part":resolved,"uid":str(item.uid),"number":number,"rank":rank})
	entries.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if inventory_sort.selected==3 and int(a.get("rank",0))!=int(b.get("rank",0)):
			return int(a.get("rank",0))>int(b.get("rank",0))
		if inventory_sort.selected==5 and a.part.get("earned_level",1)!=b.part.get("earned_level",1):
			return int(a.part.get("earned_level",1))>int(b.part.get("earned_level",1))
		if inventory_sort.selected==4 and Parts.value(a.part)!=Parts.value(b.part):return Parts.value(a.part)>Parts.value(b.part)
		if inventory_sort.selected==1 and int(a.number)!=int(b.number):
			return int(a.number)>int(b.number)
		if inventory_sort.selected==2 and str(a.part.name)!=str(b.part.name):
			return str(a.part.name).naturalnocasecmp_to(str(b.part.name))<0
		var ra := Parts.RARITIES.find(str(a.part.rarity))
		var rb := Parts.RARITIES.find(str(b.part.rarity))
		if ra!=rb:return ra>rb
		if str(a.part.name)!=str(b.part.name):return str(a.part.name)<str(b.part.name)
		return int(a.number)>int(b.number))
	var pages := maxi(1,ceili(float(entries.size())/PAGE_SIZE))
	inventory_page=clampi(inventory_page,0,pages-1)
	page_back.disabled=inventory_page==0
	page_next.disabled=inventory_page>=pages-1
	page_text.text="%d parts  ·  PAGE %d / %d"%[entries.size(),inventory_page+1,pages]
	var preview_part: Dictionary={}
	for i in range(inventory_page*PAGE_SIZE,mini(entries.size(),(inventory_page+1)*PAGE_SIZE)):
		var row: Dictionary=entries[i]
		var template: Dictionary=row.part
		var uid := str(row.uid)
		if preview_part.is_empty() or (not previous_uid.is_empty() and uid==previous_uid):
			preview_part=template
		var option := Button.new()
		var state := "NOT OWNED"
		if uid.is_empty():
			option.name="Unowned_"+str(template.id).replace("-","_")
			if market:
				var purchase_status := economy.black_market_purchase_status(str(template.id))
				state="BUY" if purchase_status=="ready" else purchase_status.to_upper().replace("_"," ")
				option.disabled=purchase_status!="ready" or not _market_service_allowed()
				option.pressed.connect(_purchase_market.bind(str(template.id)),CONNECT_DEFERRED)
			else:
				option.disabled=true
		else:
			option.name="Part_"+uid.replace("-","_")
			var status := economy.can_install_part(car_id,uid)
			state="INSTALLED" if economy.equipped_uid(car_id,selected_slot)==uid else ("OWNED" if status=="ready" else status.to_upper().replace("_"," "))
			# Even level-locked and equipped items can be inspected or protected.
			option.disabled=false
		var summary := Parts.summary(template)
		option.tooltip_text="%s · %s\n%s\n%s"%[str(template.name),str(template.rarity),summary,state]
		_connect_comparison(option,template)
		_part_tile(option,template,state,summary)
	if entries.is_empty():
		var empty := Label.new()
		empty.text="No matching parts. Complete eligible races or jobs to earn loot."
		picker_parts.add_child(empty)
	_show_comparison(preview_part)

func _market_service_allowed() -> bool:
	if not is_instance_valid(vehicle) or vehicle.linear_velocity.length() > 1.5:
		return false
	for police in get_tree().get_nodes_in_group("streetbound_police"):
		if int(police.get("wanted_level")) > 0:
			return false
	for contracts in get_tree().get_nodes_in_group("streetbound_contracts"):
		if not (contracts.get("active") as Dictionary).is_empty():
			return false
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if str(race.get("state")) in ["countdown","running"]:
			return false
	return true

func _purchase_market(template_id: String) -> void:
	if not _market_service_allowed():
		last_result = "BLACK MARKET / STOP IN FREE ROAM FIRST"
		refresh()
		return
	var result := economy.purchase_black_market(template_id)
	last_result = "BLACK MARKET / "+result.to_upper().replace("_"," ")
	refresh()

func _install_uid(uid: String) -> void:
	_change_equipment(uid,false)


func _unequip_selected() -> void:
	_change_equipment("",true)


func _change_equipment(uid: String,remove: bool,build:String="") -> void:
	var shared:bool=is_instance_valid(online_session) and online_session.active
	if shared and (not is_instance_valid(vehicle) or not vehicle.garage_ghost):
		last_result="PARK IN GARAGE TO CHANGE PARTS"
		refresh()
		return
	if not is_instance_valid(economy) or not is_instance_valid(vehicle):
		return
	if (not build.is_empty() or selected_slot in Parts.BLACK_MARKET_SLOTS) and not _market_service_allowed():
		last_result = "BLACK MARKET / STOP IN FREE ROAM FIRST"
		refresh()
		return
	var car_id := str(economy.active_id)
	var entry := Catalog.find_by_id(car_id)
	if entry.is_empty():
		return
	# Snapshot both complete, stock-derived upgrade loadouts. Applying the
	# DIFFERENCE to the active car preserves speed, steering, RPM,
	# transmission gear, position, collision state, and non-upgrade stats.
	var before: VehicleConfig = Catalog.make_configuration(entry)
	economy.apply_car_upgrades(before,car_id)
	var result := economy.apply_build(build) if not build.is_empty() else economy.unequip_part(car_id,selected_slot) if remove else \
		economy.install_part(car_id,uid)
	if result != ("removed" if remove else "installed"):
		last_result = "COULD NOT SWAP: "+result.to_upper().replace("_"," ")
		refresh()
		return
	marked.clear()
	if shared:
		online_session.set_local_car(car_id,economy)
		refresh()
		return
	var after: VehicleConfig = Catalog.make_configuration(entry)
	economy.apply_car_upgrades(after,car_id)
	vehicle.config.tire_tread_style=after.tire_tread_style
	vehicle.config.tire_braking_bonus=after.tire_braking_bonus
	var rig := vehicle.get_node_or_null("Art/Wheels")
	if is_instance_valid(rig):rig.refresh_tread()
	var affected: Array[String] = []
	for raw_key in Parts.FIELD_LABELS.keys():
		affected.append(str(raw_key))
	affected.append("audio_turbo_presence")
	affected.append("audio_flutter")
	for property in affected:
		var prior: Variant = before.get(property)
		var latest: Variant = after.get(property)
		if (typeof(prior)!=TYPE_FLOAT and typeof(prior)!=TYPE_INT) or \
				(typeof(latest)!=TYPE_FLOAT and typeof(latest)!=TYPE_INT):
			continue
		var delta := float(latest)-float(prior)
		if absf(delta)>0.000001:
			var live: Variant = vehicle.config.get(property)
			if typeof(live)==TYPE_INT:
				vehicle.config.set(property,roundi(float(live)+delta))
			else:
				vehicle.config.set(property,float(live)+delta)
	# Audio induction is a string, not a numeric modifier. Switch to turbo
	# sound on a newly boosted N/A car and back to its authored stock voice
	# when removing the turbo. Other engine-specific profiles remain intact.
	if before.boost_type!=after.boost_type:
		vehicle.boost_psi=0.0
		vehicle.config.boost_type=after.boost_type
	if before.audio_induction != after.audio_induction and \
			vehicle.config.audio_induction == before.audio_induction:
		vehicle.config.audio_induction = after.audio_induction
	if vehicle.has_method("on_upgrade_config_changed"):
		vehicle.on_upgrade_config_changed(before.nitrous_capacity_seconds)
	last_result = "PART REMOVED  /  VEHICLE UPDATED" if remove else \
		"UPGRADE INSTALLED  /  VEHICLE UPDATED"
	refresh()

func _build_locker()->void:
	locker=Panel.new()
	locker.name="BuildsAndInbox"
	locker.size=DESIGN
	locker.add_theme_stylebox_override("panel",_panel_style(Color("#0b0e15"),INVENTORY_ACCENT,1,6))
	frame.add_child(locker)
	locker.hide()
	get_node("/root/MenuNavigation").register_scope(locker,20,_close_locker)
	_label(locker,"EQUIPMENT  /  UNCLAIMED",24,INK,Vector2(30,22),Vector2(570,42))
	_make_button(locker,"BACK",Vector2(1010,22),Vector2(140,38),_close_locker)
	locker_items=ItemList.new()
	locker_items.select_mode=ItemList.SELECT_MULTI
	locker_items.position=Vector2(30,85)
	locker_items.size=Vector2(630,390)
	locker_items.fixed_icon_size=Vector2i(42,42)
	locker_items.multi_selected.connect(_inspect_pending)
	locker.add_child(locker_items)
	_make_button(locker,"PREV",Vector2(30,495),Vector2(100,40),_turn_page.bind(-1))
	_make_button(locker,"NEXT",Vector2(140,495),Vector2(100,40),_turn_page.bind(1))
	_make_button(locker,"CLAIM SELECTED",Vector2(255,495),Vector2(210,40),_claim.bind(false))
	_make_button(locker,"CLAIM PAGE",Vector2(480,495),Vector2(180,40),_claim.bind(true))
	locker_info=_label(locker,"",15,INK,Vector2(32,550),Vector2(630,90))
	locker_info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_label(locker,"SAVED BUILDS",21,INK,Vector2(705,88),Vector2(430,38))
	build_name=LineEdit.new()
	build_name.max_length=24
	build_name.placeholder_text="Name this loadout"
	build_name.position=Vector2(705,145)
	build_name.size=Vector2(264,42)
	locker.add_child(build_name)
	_make_button(locker,"SAVE",Vector2(985,145),Vector2(160,42),_save_preset)
	build_list=OptionButton.new()
	build_list.position=Vector2(705,212)
	build_list.size=Vector2(264,42)
	build_list.item_selected.connect(_inspect_build)
	locker.add_child(build_list)
	_make_button(locker,"EQUIP",Vector2(985,212),Vector2(160,42),_equip_preset)
	locker_message=_label(locker,"",16,Color("#70deed"),Vector2(705,280),Vector2(432,340))
	locker_message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	locker_message.vertical_alignment=VERTICAL_ALIGNMENT_TOP

func _close_locker()->void:
	locker.hide()
	refresh()
	locker_link.grab_focus()

func _open_locker()->void:
	locker.show()
	_turn_page(0)
	build_list.clear()
	var builds:Variant=economy.presets.get(economy.active_id,{})
	if builds is Dictionary:
		for title in builds:build_list.add_item(str(title))
	_inspect_build(build_list.selected)
	if economy.inbox.count>0:locker_items.grab_focus()
	else:build_name.grab_focus()

func _turn_page(delta:int)->void:
	var box:=economy.inbox
	inbox_page=clampi(inbox_page+delta,0,maxi(0,box.pages.size()-1))
	page_key="" if box.pages.is_empty() else box.pages.keys()[inbox_page]
	locker_items.clear()
	for raw in box.read_page(page_key):
		var part:=Parts.resolve_item(raw)
		var index:=locker_items.add_item("%s    %s    Lv %d    %s"%[part.name,part.rarity,raw.get("earned_level",1),raw.uid],_part_icon(_part_art_slot(part)))
		locker_items.set_item_custom_fg_color(index,Parts.rarity_color(part.rarity))
		locker_items.set_item_metadata(index,part)
	locker_info.text="%d pending    /    %d spaces including reserve    /    Page %d of %d"%[box.count,2756-economy.upgrade_inventory.size()-economy.reserve.size(),inbox_page+1,maxi(1,box.pages.size())]
	if box.count==0:locker_info.text="All rewards collected. New parts arrive here when storage fills."
	elif locker_items.item_count==0:locker_info.text="Page unreadable. Restore the corresponding reward file from backup."

func _inspect_pending(index:int,selected:bool)->void:
	if not selected:return
	var part:Dictionary=locker_items.get_item_metadata(index)
	var a:=Parts.rating(_candidate_config({}))
	var b:=Parts.rating(_candidate_config(part))
	locker_info.text="Road estimate   %s %d → %s %d   /   %s\n%s"%[a["class"],a.score,b["class"],b.score,part.specialty,Parts.summary(part)]

func _claim(all:bool)->void:
	var ids:Array=[]
	for i in locker_items.item_count:
		if all or locker_items.is_selected(i):ids.append(locker_items.get_item_metadata(i).item_uid)
	var result:=economy.claim_pending(page_key,ids)
	_turn_page(0)
	locker_info.text=result.replace("_"," ").capitalize()+"   /   "+locker_info.text

func _inspect_build(index:int)->void:
	locker_message.text="%d / %d presets    ·    Upgrade a bay for more slots.\n\n"%[build_list.item_count,economy.preset_limit()]
	if index<0:return
	var data:=economy.build_preview(build_list.get_item_text(index))
	if data.result!="ready":
		locker_message.text+=str(data.result).replace("_"," ").capitalize()+" "+str(data.get("detail",""))
		return
	var a:=Parts.rating(_candidate_config({}))
	locker_message.text+="Road estimate   %s %d → %s %d\n"%[a["class"],a.score,data.rating["class"],data.rating.score]
	for part in data.parts:locker_message.text+="\n%s   /   %s"%[part.name,part.specialty]

func _save_preset()->void:
	var result:=economy.save_build(build_name.text)
	_open_locker()
	locker_message.text=result.replace("_"," ").capitalize()+"   "+locker_message.text

func _equip_preset()->void:
	if build_list.selected<0:return
	last_result=""
	_change_equipment("",false,build_list.get_item_text(build_list.selected))
	_inspect_build(build_list.selected)
	locker_message.text=(last_result if not last_result.is_empty() else "Sent to host")+"\n"+locker_message.text
