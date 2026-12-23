extends CanvasLayer
## Shared modal for all authored minigame profiles.
signal finished(fraction: float, elapsed: float)
signal action_performed(action: String, value: Variant)
const Session=preload("res://scripts/robbery/robbery_session.gd")
const ORANGE=Color("#f5a44d")
const GREEN=Color("#84d5a2")
var session=Session.new()
var root_panel: PanelContainer
var timer_label: Label
var timer_bar: ProgressBar
var score_label: Label
var bag_label: Label
var content: VBoxContainer
var bag_items: FlowContainer
var previous_pause:=false
var owns_pause:=false
var modal_active:=false
var refresh_pending:=false
var title_text: String

class LootTile extends Button:
	var popup
	var item_id: String
	func _get_drag_data(_at: Vector2) -> Variant:
		if not popup.session.item_available(item_id):return null
		var preview:=Label.new()
		preview.text=text
		preview.add_theme_color_override("font_color",Color("#f5a44d"))
		set_drag_preview(preview)
		return {"robbery_item":item_id,"source":popup.get_instance_id()}

class BagDrop extends PanelContainer:
	var popup
	func _can_drop_data(_at: Vector2,data: Variant) -> bool:
		return data is Dictionary and data.get("source")==popup.get_instance_id() and popup.session.item_available(str(data.get("robbery_item","")))
	func _drop_data(_at: Vector2,data: Variant) -> void:
		popup.take(str(data.robbery_item))

class GlassVisual extends Control:
	var damage:=0
	var broken:=false
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color("#273b45") if not broken else Color("#222b30"))
		draw_rect(Rect2(Vector2(3,3),size-Vector2(6,6)),Color("#89adba"),false,2)
		if damage>0:
			var center:=size*Vector2(0.47,0.43)
			for i in range(7 if broken else 3+damage):
				var direction:=Vector2.from_angle(float(i)*TAU/7.0)
				var edge:=center+direction*minf(size.x,size.y)*0.48
				draw_polyline(PackedVector2Array([center,center+direction*minf(size.x,size.y)*0.21+Vector2(5,-4),edge]),Color("#d2e5eb"),2.0)
		if broken:
			draw_rect(Rect2(Vector2(12,12),size-Vector2(24,24)),Color("#131c22"),false,3)

func start(offer: Dictionary,maximum_cash: int,seed_value: int,crew_factor: float,location: String,pause_world: bool=true) -> bool:
	if not session.begin(offer,maximum_cash,seed_value,crew_factor):return false
	title_text=location
	layer=30
	process_mode=Node.PROCESS_MODE_ALWAYS
	previous_pause=get_tree().paused
	modal_active=true
	owns_pause=pause_world
	if pause_world:get_tree().paused=true
	_build()
	return true

func _style(fill: Color,edge: Color) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=fill;style.border_color=edge
	style.set_border_width_all(1);style.set_corner_radius_all(9)
	style.content_margin_left=12;style.content_margin_right=12
	style.content_margin_top=10;style.content_margin_bottom=10
	return style

func _label(parent: Node,value: String,size: int=16,color: Color=Color("#edf2f6")) -> Label:
	var label:=Label.new()
	label.text=value;label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _button(parent: Node,value: String,action: Callable) -> Button:
	var button:=Button.new();button.text=value
	button.custom_minimum_size.y=40
	button.pressed.connect(action);parent.add_child(button)
	return button

func _build() -> void:
	var shade:=ColorRect.new()
	shade.color=Color(0.025,0.035,0.05,0.93)
	add_child(shade);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin:=MarginContainer.new()
	shade.add_child(margin);margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+side,18)
	root_panel=PanelContainer.new()
	root_panel.add_theme_stylebox_override("panel",_style(Color("#121923"),Color("#525d6b")))
	margin.add_child(root_panel)
	var layout:=VBoxContainer.new();root_panel.add_child(layout)
	layout.add_theme_constant_override("separation",8)
	_label(layout,"ROBBERY / "+title_text.to_upper(),24,ORANGE)
	var header:=HBoxContainer.new();layout.add_child(header)
	timer_label=_label(header,"",22,ORANGE);timer_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	# These readouts are compact single-line values, not body copy. Wrapping
	# a label without a width allows HBox to allocate it one character and
	# expands the entire header vertically as the score changes.
	timer_label.autowrap_mode=TextServer.AUTOWRAP_OFF
	score_label=_label(header,"",19,GREEN)
	score_label.autowrap_mode=TextServer.AUTOWRAP_OFF
	score_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	timer_bar=ProgressBar.new();timer_bar.show_percentage=false
	timer_bar.max_value=session.seconds;timer_bar.custom_minimum_size.y=9;layout.add_child(timer_bar)
	var scroll:=ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	content=VBoxContainer.new()
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation",8)
	scroll.add_child(content)
	var drop:=BagDrop.new();drop.popup=self
	drop.add_theme_stylebox_override("panel",_style(Color("#202d29"),GREEN))
	layout.add_child(drop)
	var bag_layout:=VBoxContainer.new();drop.add_child(bag_layout)
	bag_label=_label(bag_layout,"",17,GREEN);bag_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_label(bag_layout,"Drag here, or select an item. Select a bag item to put it back.",13).mouse_filter=Control.MOUSE_FILTER_IGNORE
	bag_items=HFlowContainer.new();bag_layout.add_child(bag_items)
	_button(layout,"LEAVE WITH CURRENT LOOT",_finish)
	_refresh()

func _schedule_refresh() -> void:
	if refresh_pending:return
	refresh_pending=true
	call_deferred("_refresh")

func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child);child.queue_free()

func _refresh() -> void:
	refresh_pending=false
	if not is_instance_valid(content) or session.ended:return
	_clear_children(content);_clear_children(bag_items)
	if not session.unlocked:
		_label(content,"STAGE 1 / CIRCUIT SYNCHRONIZATION",20,ORANGE)
		_label(content,"Rotate the fictional signal modules to match their illuminated target directions. Complete all six to unlock the vault collection stage.")
		var grid:=GridContainer.new();grid.columns=3;content.add_child(grid)
		var arrows:=["↑","→","↓","←"]
		for i in session.circuit.size():
			var tile:=_button(grid,"%s  → target %s"%[arrows[session.circuit[i]],arrows[session.targets[i]]],_rotate.bind(i))
			tile.custom_minimum_size=Vector2(125,74)
			if session.circuit[i]==session.targets[i]:tile.modulate=GREEN
	else:
		var station: Dictionary=session.stations[session.index]
		var nav:=HBoxContainer.new();content.add_child(nav)
		var left:=_button(nav,"‹",_navigate.bind(-1));left.disabled=session.index==0
		var caption:=_label(nav,"%s  /  %d OF %d"%[station.name.to_upper(),session.index+1,session.stations.size()],19)
		caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL;caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		var right:=_button(nav,"›",_navigate.bind(1));right.disabled=session.index==session.stations.size()-1
		if session.tier=="bank":_label(content,"STAGE 2 / VAULT COLLECTION",16,ORANGE)
		var tools:=HBoxContainer.new();content.add_child(tools)
		for name in ["Hands",session.tool] if session.tool!="Hands" else ["Hands"]:
			var tool_button:=_button(tools,name,_choose_tool.bind(name))
			tool_button.disabled=session.selected_tool==name
		if station.gate=="glass":
			var glass:=GlassVisual.new()
			glass.custom_minimum_size.y=100
			glass.damage=int(station.initial_hits)-int(station.hits)
			glass.broken=int(station.hits)==0
			glass.mouse_filter=Control.MOUSE_FILTER_IGNORE
			content.add_child(glass)
		if int(station.hits)>0:
			var action:=_button(content,("STRIKE DISPLAY" if station.gate=="glass" else "OPEN DISPLAY")+"  /  %d LEFT"%int(station.hits),_interact)
			action.disabled=session.selected_tool!=session.tool
			_label(content,"Items become available when the display is opened.",14)
		else:
			_label(content,"COLLECT AVAILABLE ITEMS",16,ORANGE)
		var items:=GridContainer.new();items.columns=3;content.add_child(items)
		var icons: Dictionary={"diamond":"◆","necklace":"◇","watch":"◉","cash":"▤","gold":"▰","box":"▣"}
		for item in station.items:
			var tile:=LootTile.new();tile.popup=self;tile.item_id=str(item.id)
			tile.text="%s  %s\n$%s  /  %d slots"%[icons.get(item.art,"◆"),item.name,str(floori(float(session.max_cash)*float(item.points)/float(session.max_points))),item.size]
			tile.custom_minimum_size=Vector2(120,65)
			tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			tile.disabled=int(station.hits)>0 or session.used()+int(item.size)>session.capacity
			tile.pressed.connect(take.bind(str(item.id)))
			items.add_child(tile)
		if station.items.is_empty():_label(content,"Display empty. Move to another station.",14)
	for item in session.bag:
		var entry:=_button(bag_items,"%s ×"%item.name,_discard.bind(str(item.id)))
		entry.custom_minimum_size.y=28
	_update_readout()

func _act(action: String, value: Variant=null) -> void:
	if session.apply_action(action,value):
		action_performed.emit(action,value)
		_schedule_refresh()

func _choose_tool(value: String) -> void:
	_act("tool",value)

func _navigate(delta: int) -> void:
	_act("navigate",delta)

func _rotate(index: int) -> void:
	_act("rotate",index)

func _interact() -> void:
	_act("interact")

func take(id: String) -> void:
	_act("collect",id)

func _discard(id: String) -> void:
	_act("discard",id)

func _update_readout() -> void:
	if not is_instance_valid(timer_label):return
	timer_label.text="TIME  %.1fs"%session.remaining
	timer_bar.value=session.remaining
	score_label.text="$%d / $%d  •  %d%%"%[session.cash(),session.max_cash,roundi(session.fraction()*100.0)]
	bag_label.text="LOOT BAG  /  %d of %d slots"%[session.used(),session.capacity]

func _process(dt: float) -> void:
	if not modal_active or session.ended:return
	if session.tick(dt):
		_finish();return
	_update_readout()

func _input(event: InputEvent) -> void:
	if modal_active and event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_finish()

func _finish() -> void:
	if session.ended:return
	var elapsed: float=session.seconds-session.remaining
	var result: float=session.finish()
	_release_pause()
	finished.emit(result,elapsed)
	queue_free()

func cancel() -> void:
	session.ended=true
	_release_pause()
	queue_free()

func _release_pause() -> void:
	modal_active=false
	if owns_pause:
		owns_pause=false
		if is_inside_tree():get_tree().paused=previous_pause

func _exit_tree() -> void:
	_release_pause()
