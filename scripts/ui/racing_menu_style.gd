extends RefCounted
## Shared racing-menu presentation; no changes to navigation or saved settings.
const INK := Color("#101318")
const PANEL := Color("#20262e")
const EDGE := Color("#48515c")
const TEXT := Color("#e8edf2")
const MUTED := Color("#aab2bd")
const POSITIVE := Color("#43c98c")
const DANGER := Color("#e54c4c")
const NITROUS := Color("#48b9e9")
const INSTRUMENT := Color("#101318",.92)
const TRACK := Color("#343d47")
const ACCENT := Color("#ff8b24")
const ACTIVE := Color("#a94b0b")

static func surface(fill: Color, edge: Color, radius: int = 3) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style

static func button(button_node: Button, selected: bool = false, font_px: int = 16, danger: bool = false) -> void:
	# Composite cards have their own white text/art; keep the dark selected
	# surface for them while ordinary primary actions use solid orange.
	var solid_primary:=selected and not button_node.text.is_empty()
	var normal := surface((ACCENT if solid_primary else Color("#563318")) if selected else PANEL if not danger else Color("#38292b"), ACCENT if selected else EDGE)
	normal.set_content_margin_all(6)
	if selected:
		normal.border_width_left = 4
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = (Color("#ffac60") if solid_primary else Color("#6b4020")) if selected else Color("#343d47")
	hover.border_color = ACCENT
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = (Color("#df711b") if solid_primary else Color("#432a18")) if selected else INK
	var focus := surface(Color.TRANSPARENT, TEXT if solid_primary else ACCENT, 3)
	focus.draw_center = false
	focus.set_border_width_all(2)
	var disabled := surface(Color("#181c21"), Color("#343a42"))
	disabled.set_content_margin_all(6)
	button_node.add_theme_stylebox_override("normal",normal)
	button_node.add_theme_stylebox_override("hover",hover)
	button_node.add_theme_stylebox_override("pressed",pressed)
	button_node.add_theme_stylebox_override("focus",focus)
	button_node.add_theme_stylebox_override("disabled",disabled)
	for color_key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		button_node.add_theme_color_override(color_key,INK if solid_primary else TEXT)
	button_node.add_theme_color_override("font_disabled_color",Color("#89939e"))
	button_node.add_theme_font_size_override("font_size",font_px)
	button_node.focus_mode=Control.FOCUS_ALL
	button_node.clip_text=true

static var _icons: Dictionary={}
static func _svg_icon(key: String, svg: String) -> Texture2D:
	if not _icons.has(key):
		var image := Image.new()
		if image.load_svg_from_string(svg)!=OK:return null
		_icons[key]=ImageTexture.create_from_image(image)
	return _icons[key] as Texture2D

static func toggle(node: CheckBox) -> void:
	button(node,false,15)
	var on := _svg_icon("on",'<svg xmlns="http://www.w3.org/2000/svg" width="38" height="20"><rect x="1" y="1" width="36" height="18" rx="9" fill="#e87613"/><circle cx="27" cy="10" r="7" fill="#ffffff"/></svg>')
	var off := _svg_icon("off",'<svg xmlns="http://www.w3.org/2000/svg" width="38" height="20"><rect x="1" y="1" width="36" height="18" rx="9" fill="#454d57"/><circle cx="11" cy="10" r="7" fill="#d4d8df"/></svg>')
	if on!=null and off!=null:
		node.add_theme_icon_override("checked",on)
		node.add_theme_icon_override("unchecked",off)
		node.add_theme_icon_override("checked_disabled",on)
		node.add_theme_icon_override("unchecked_disabled",off)
	node.layout_direction=Control.LAYOUT_DIRECTION_RTL

static func slider(node: HSlider) -> void:
	var track := surface(Color("#434b55"),Color.TRANSPARENT,3)
	track.content_margin_top=3
	track.content_margin_bottom=3
	var filled := track.duplicate() as StyleBoxFlat
	filled.bg_color=ACCENT
	node.add_theme_stylebox_override("slider",track)
	node.add_theme_stylebox_override("grabber_area",filled)
	node.add_theme_stylebox_override("grabber_area_highlight",filled)
	var thumb := _svg_icon("thumb",'<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><circle cx="8" cy="8" r="7" fill="#ffffff" stroke="#ff8b24" stroke-width="2"/></svg>')
	if thumb!=null:
		node.add_theme_icon_override("grabber",thumb)
		node.add_theme_icon_override("grabber_highlight",thumb)

## Shared search/input appearance; text remains editable and keyboard focusable.
static func field(node: LineEdit) -> void:
	var normal := surface(PANEL,EDGE,5)
	normal.set_content_margin_all(9)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color=ACCENT
	focus.set_border_width_all(2)
	node.add_theme_stylebox_override("normal",normal)
	node.add_theme_stylebox_override("focus",focus)
	node.add_theme_color_override("font_color",TEXT)
	node.add_theme_color_override("font_placeholder_color",MUTED)
	node.add_theme_color_override("caret_color",TEXT)
	node.add_theme_color_override("selection_color",ACTIVE)


## Vehicle Spotlight / Showroom Focus composition. A display-only panel:
## browsing never equips a vehicle or changes a purchase/ownership action.
static func vehicle_spotlight(parent: Container, caption: String) -> Dictionary:
	var panel:=PanelContainer.new()
	panel.name="VehicleSpotlight"
	panel.custom_minimum_size.x=292
	var skin:=surface(PANEL,EDGE,3)
	skin.set_content_margin_all(16)
	skin.border_width_top=3
	skin.border_color=ACCENT
	panel.add_theme_stylebox_override("panel",skin)
	parent.add_child(panel)
	var body:=VBoxContainer.new()
	body.add_theme_constant_override("separation",6)
	panel.add_child(body)
	var title:=Label.new()
	title.text=caption
	title.add_theme_color_override("font_color",ACCENT)
	title.add_theme_font_size_override("font_size",12)
	body.add_child(title)
	var name_label:=Label.new()
	name_label.add_theme_font_size_override("font_size",20)
	name_label.add_theme_color_override("font_color",TEXT)
	name_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	name_label.custom_minimum_size.y=30
	body.add_child(name_label)
	var stage:=PanelContainer.new()
	stage.add_theme_stylebox_override("panel",surface(INK,TRACK,3))
	stage.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_child(stage)
	var picture:=TextureRect.new()
	picture.name="SpotlightVehicle"
	picture.custom_minimum_size=Vector2(0,85)
	picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stage.add_child(picture)
	var specs:=Label.new()
	specs.name="SpotlightSpecs"
	specs.add_theme_font_size_override("font_size",14)
	specs.add_theme_color_override("font_color",TEXT)
	specs.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	body.add_child(specs)
	var ratings=preload("res://scripts/ui/vehicle_stat_panel.gd").new()
	ratings.configure(false,true)
	body.add_child(ratings)
	var hint:=Label.new()
	hint.add_theme_color_override("font_color",MUTED)
	hint.add_theme_font_size_override("font_size",11)
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)
	return {"panel":panel,"name":name_label,"picture":picture,"specs":specs,"ratings":ratings,"hint":hint,"id":""}


static func show_vehicle(widgets: Dictionary,entry: Dictionary,config: VehicleConfig=null,note: String="") -> void:
	if widgets.is_empty():return
	var name_label: Label=widgets.name
	var photo: TextureRect=widgets.picture
	var specs: Label=widgets.specs
	var hint: Label=widgets.hint
	if entry.is_empty():
		widgets.id=""
		name_label.text="NO MATCHING VEHICLES"
		photo.texture=null
		specs.text=""
		widgets.ratings.clear_stats()
		hint.text=note
		return
	var id:=str(entry.id)
	if str(widgets.id)!=id or photo.texture==null:
		var path:=str(entry.get("texture",""))
		photo.texture=load(path) as Texture2D if ResourceLoader.exists(path,"Texture2D") else null
		widgets.id=id
	name_label.text=str(entry.display_name)
	var Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
	var data:Dictionary=Stats.measure(config) if config!=null else Stats.stock(entry)
	var drive:String=["FWD","RWD","AWD"][int(config.drivetrain)] if config!=null else str(entry.drivetrain)
	specs.text="%s  ·  HEALTH %d"%[drive,roundi(config.max_health_points) if config!=null else int(entry.get("max_health_points",2000))]
	widgets.ratings.show_stats(data,"FITTED" if config!=null else "STOCK")
	hint.text=note
