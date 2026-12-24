extends CanvasLayer
## Shared modal for all authored minigame profiles.
signal finished(fraction: float, elapsed: float)
signal action_performed(action: String, value: Variant)
const Session=preload("res://scripts/robbery/robbery_session.gd")
const ORANGE=Color("#f5a44d")
const GREEN=Color("#84d5a2")
const INK=Color("#f4f7fb")
const MUTED=Color("#aebdca")
const PROFILES={
	"generic":["COLLECTION RUN","Sort valuable finds",Color("#80b5e6")],
	"warehouse":["CARGO SORT","Balance bulk against value",Color("#eab56b")],
	"pawn":["COLLECTOR'S CACHE","Look for compact collectibles",Color("#b4a0ed")],
	"convenience":["QUICK COLLECTION","Make every slot count",Color("#72d1b1")],
	"jewelry":["GEM COLLECTION","Open abstract display tiles",Color("#87d8ec")],
	"bank":["SIGNAL VAULT","Match six signals, then collect",Color("#e4c675")]
}
var accent:=ORANGE
var feedback_label:Label
var bag_meter:ProgressBar
var feedback_tween:Tween
var time_warning:=false
var loot_grid:GridContainer
var root_body:HBoxContainer
var exit_button:Button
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

func start(offer: Dictionary,maximum_cash: int,seed_value: int,crew_factor: float,location: String,pause_world: bool=true,cargo_kg:int=0) -> bool:
	if not session.begin(offer,maximum_cash,seed_value,crew_factor,cargo_kg):return false
	title_text=location
	accent=PROFILES[session.tier][2]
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
	style.set_border_width_all(1);style.set_corner_radius_all(8)
	style.content_margin_left=12;style.content_margin_right=12
	style.content_margin_top=7;style.content_margin_bottom=7
	return style

func _label(parent: Node,value: String,size: int=16,color: Color=Color("#edf2f6")) -> Label:
	var label:=Label.new()
	label.text=value;label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _skin_button(button:Button,highlight:bool=false,tile:bool=false)->void:
	var base:=Color("#223142") if not highlight else Color("#30443d")
	var edge:=Color("#495d70") if not highlight else accent
	for mode in ["normal","hover","pressed","disabled"]:
		var fill:=base
		if mode=="hover":fill=base.lightened(.12)
		elif mode=="pressed":fill=base.darkened(.18)
		elif mode=="disabled":fill=Color("#17212a")
		var style:=_style(fill,edge if mode!="disabled" else Color("#34404b"))
		style.content_margin_left=6;style.content_margin_right=6
		button.add_theme_stylebox_override(mode,style)
	button.add_theme_stylebox_override("focus",_style(Color(0,0,0,0),Color("#dfeaf5")))
	button.add_theme_color_override("font_color",INK)
	button.add_theme_color_override("font_hover_color",INK)
	button.add_theme_color_override("font_disabled_color",Color("#8a98a6"))
	button.add_theme_font_size_override("font_size",17 if tile else 17)
func _button(parent: Node,value: String,action: Callable,key:String="",highlight:bool=false) -> Button:
	var button:=Button.new();button.text=value
	button.custom_minimum_size.y=37
	_skin_button(button,highlight)
	if not key.is_empty():button.name=key
	button.pressed.connect(action);parent.add_child(button)
	return button
func _meter(parent:Node,maximum:float,tint:Color,height:float)->ProgressBar:
	var meter:=ProgressBar.new()
	meter.max_value=maximum;meter.show_percentage=false
	meter.custom_minimum_size.y=height
	meter.add_theme_stylebox_override("background",_style(Color("#253140"),Color("#364556")))
	meter.add_theme_stylebox_override("fill",_style(tint,tint))
	parent.add_child(meter)
	return meter

func _build() -> void:
	var shade:=ColorRect.new()
	shade.color=Color(0.025,0.035,0.05,0.94)
	add_child(shade);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin:=MarginContainer.new()
	shade.add_child(margin);margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+side,18)
	root_panel=PanelContainer.new()
	root_panel.add_theme_stylebox_override("panel",_style(Color("#111a24"),Color("#536576")))
	margin.add_child(root_panel)
	var layout:=VBoxContainer.new();root_panel.add_child(layout)
	layout.add_theme_constant_override("separation",8)
	var title:=HBoxContainer.new();layout.add_child(title)
	var heading:=_label(title,str(PROFILES[session.tier][0]),23,accent)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var location:=_label(title,title_text.to_upper(),15,MUTED)
	location.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	location.autowrap_mode=TextServer.AUTOWRAP_OFF
	location.clip_text=true
	location.custom_minimum_size.x=300
	var header:=HBoxContainer.new();layout.add_child(header)
	timer_label=_label(header,"",21,accent);timer_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	timer_label.autowrap_mode=TextServer.AUTOWRAP_OFF
	score_label=_label(header,"",19,GREEN)
	score_label.autowrap_mode=TextServer.AUTOWRAP_OFF
	score_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	timer_bar=_meter(layout,session.seconds,accent,8)
	root_body=HBoxContainer.new()
	root_body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	root_body.add_theme_constant_override("separation",12)
	layout.add_child(root_body)
	var workbench:=PanelContainer.new()
	workbench.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	workbench.add_theme_stylebox_override("panel",_style(Color("#172330"),Color("#394958")))
	root_body.add_child(workbench)
	var scroll:=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	workbench.add_child(scroll)
	content=VBoxContainer.new()
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation",8)
	scroll.add_child(content)
	var drop:=BagDrop.new();drop.popup=self
	drop.custom_minimum_size.x=340
	drop.add_theme_stylebox_override("panel",_style(Color("#172924"),Color("#3c6452")))
	root_body.add_child(drop)
	var bag_layout:=VBoxContainer.new();drop.add_child(bag_layout)
	bag_layout.add_theme_constant_override("separation",8)
	_label(bag_layout,"VEHICLE CARGO",18,GREEN).mouse_filter=Control.MOUSE_FILTER_IGNORE
	bag_label=_label(bag_layout,"",15,GREEN);bag_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bag_meter=_meter(bag_layout,session.capacity,GREEN,9)
	_label(bag_layout,"Click or drag to collect. Select a collected item to return it.",13,MUTED).mouse_filter=Control.MOUSE_FILTER_IGNORE
	var bag_scroll:=ScrollContainer.new()
	bag_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	bag_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	bag_scroll.set_drag_forwarding(Callable(),drop._can_drop_data,drop._drop_data)
	bag_layout.add_child(bag_scroll)
	bag_items=HFlowContainer.new()
	bag_items.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	bag_items.add_theme_constant_override("h_separation",5)
	bag_items.add_theme_constant_override("v_separation",5)
	bag_scroll.add_child(bag_items)
	bag_items.set_drag_forwarding(Callable(),drop._can_drop_data,drop._drop_data)
	feedback_label=_label(layout,"READY  •  "+str(PROFILES[session.tier][1]),16,accent)
	feedback_label.autowrap_mode=TextServer.AUTOWRAP_OFF
	feedback_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	var footer:=HBoxContainer.new();layout.add_child(footer)
	var shortcuts:=_label(footer,"TAB / FOCUS   •   ENTER / SELECT   •   ESC / FINISH",15,MUTED)
	shortcuts.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	exit_button=_button(footer,"FINISH COLLECTION  ›",_finish,"Finish",true)
	exit_button.custom_minimum_size.x=225
	_refresh()
	var initial_focus:=_first_available(content)
	if is_instance_valid(initial_focus):initial_focus.grab_focus.call_deferred()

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
	var prior_focus:=get_viewport().gui_get_focus_owner()
	var previous_key:=str(prior_focus.name) if is_instance_valid(prior_focus) else ""
	_clear_children(content);_clear_children(bag_items)
	if not session.unlocked:
		var matched:=0
		for i in session.circuit.size():
			if session.circuit[i]==session.targets[i]:matched+=1
		_label(content,"01 / SIGNAL MATCH     %d OF 6"%matched,19,accent)
		_label(content,"Rotate each illuminated symbol until it matches the target. All six matches unlock the next stage.",14,MUTED)
		_meter(content,6,accent,8).value=matched
		var grid:=GridContainer.new();grid.columns=3;grid.add_theme_constant_override("h_separation",8);grid.add_theme_constant_override("v_separation",8);content.add_child(grid)
		var arrows:=["↑","→","↓","←"]
		for i in session.circuit.size():
			var same:bool=session.circuit[i]==session.targets[i]
			var tile:=_button(grid,"%02d   %s\n%s   →   %s\n%s"%[i+1,"MATCHED" if same else "ROTATE",arrows[session.circuit[i]],arrows[session.targets[i]],"SYNCED" if same else "PRESS TO TURN"],_rotate.bind(i),"Signal%d"%i,same)
			tile.custom_minimum_size=Vector2(95,130)
			tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			tile.tooltip_text="Symbol %s; target %s; %s"%[arrows[session.circuit[i]],arrows[session.targets[i]],"matched" if same else "rotate"]
	else:
		var station: Dictionary=session.stations[session.index]
		_label(content,("02 / COLLECTION" if session.tier=="bank" else "COLLECTION STATIONS")+"    %d / %d"%[session.index+1,session.stations.size()],18,accent)
		var nav:=HBoxContainer.new();nav.add_theme_constant_override("separation",5);content.add_child(nav)
		var left:=_button(nav,"‹",_navigate.bind(-1),"Previous");left.disabled=session.index==0
		left.custom_minimum_size.x=38
		for i in session.stations.size():
			var station_data:Dictionary=session.stations[i]
			var text_value:="%d  %s"%[i+1,"OPEN" if int(station_data.hits)==0 else "SEALED"]
			var tile:=_button(nav,text_value,_navigate_to.bind(i),"Station%d"%i,i==session.index)
			tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			tile.tooltip_text=station_data.name
			tile.disabled=i==session.index
		var right:=_button(nav,"›",_navigate.bind(1),"Next");right.disabled=session.index==session.stations.size()-1
		right.custom_minimum_size.x=38
		var line:=HBoxContainer.new();content.add_child(line)
		var caption:=_label(line,station.name.to_upper(),18,INK)
		caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var count:=_label(line,"%d ITEMS  •  %s"%[station.items.size(),"AVAILABLE" if int(station.hits)==0 else "SEALED"],13,GREEN if int(station.hits)==0 else accent)
		count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
		count.autowrap_mode=TextServer.AUTOWRAP_OFF
		if int(station.hits)>0:
			var gate:=HBoxContainer.new();content.add_child(gate)
			var glass:=GlassVisual.new()
			glass.custom_minimum_size=Vector2(84,50)
			glass.damage=int(station.initial_hits)-int(station.hits)
			glass.broken=false
			glass.mouse_filter=Control.MOUSE_FILTER_IGNORE
			gate.add_child(glass)
			var action:=_button(gate,("ADVANCE DISPLAY" if station.gate=="glass" else "ACTIVATE DISPLAY")+"   %d LEFT"%int(station.hits),_interact,"Interact",true)
			action.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			action.disabled=session.selected_tool!=session.tool
			if session.tool!="Hands":
				var tool_button:=_button(gate,"SELECT "+session.tool.to_upper(),_choose_tool.bind(session.tool),"Tool")
				tool_button.disabled=session.selected_tool==session.tool
		else:
			_label(content,"AVAILABLE   •   Compare value and weight",14,MUTED)
		var items:=GridContainer.new();items.columns=3;items.add_theme_constant_override("h_separation",7);items.add_theme_constant_override("v_separation",7);content.add_child(items)
		loot_grid=items
		var icons: Dictionary={"diamond":"◆","necklace":"◇","watch":"◉","cash":"▤","gold":"▰","box":"▣"}
		for item in station.items:
			var tile:=LootTile.new();tile.popup=self;tile.item_id=str(item.id)
			tile.name="Loot"+str(item.id).replace(":","_")
			var item_value:=floori(float(session.max_cash)*float(item.points)/float(session.max_points))
			var weight_text:="%d KG"%int(item.weight_kg)
			tile.text="%s   %s\n$%s  •  %s"%[icons.get(item.art,"◆"),item.name,str(item_value),weight_text]
			tile.custom_minimum_size=Vector2(105,87)
			tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			_skin_button(tile,false,true)
			tile.disabled=int(station.hits)>0 or session.used()+int(item.weight_kg)>session.capacity
			tile.tooltip_text=item.name+" / "+weight_text+" / $"+str(item_value)+(" / Open display first" if int(station.hits)>0 else " / Not enough cargo space" if tile.disabled else " / Collect")
			tile.pressed.connect(take.bind(str(item.id)))
			items.add_child(tile)
		if station.items.is_empty():_label(content,"COLLECTION COMPLETE   •   Try another station",15,GREEN)
	for item in session.bag:
		var entry:=_button(bag_items,"%s  •  %d KG  ×"%[item.name,item.weight_kg],_discard.bind(str(item.id)),"Bag"+str(item.id).replace(":","_"),true)
		entry.custom_minimum_size.y=31
		entry.tooltip_text="Return %s (%d kg)"%[item.name,item.weight_kg]
	if not previous_key.is_empty():
		var next_focus:=root_panel.find_child(previous_key,true,false) as Button
		if not is_instance_valid(next_focus) or next_focus.disabled:
			next_focus=_first_available(content)
		if is_instance_valid(next_focus):next_focus.grab_focus()
	_update_readout()

func _first_available(node:Node)->Button:
	for child in node.get_children():
		if child is Button and not child.disabled:return child
		var found:=_first_available(child)
		if is_instance_valid(found):return found
	return null

func _navigate_to(target:int)->void:
	# Keep the existing one-step replay protocol: no new remote action type.
	if target<0 or target>=session.stations.size():return
	while session.index!=target:
		var step:=1 if target>session.index else -1
		var old:int=session.index
		_act("navigate",step)
		if old==session.index:break

func _feedback(message:String,tint:Color)->void:
	if not is_instance_valid(feedback_label):return
	feedback_label.text=message
	feedback_label.add_theme_color_override("font_color",tint)
	if feedback_tween:feedback_tween.kill()
	feedback_label.modulate=Color.WHITE
	feedback_tween=create_tween()
	feedback_tween.tween_property(feedback_label,"modulate:a",.65,.22)
	feedback_tween.tween_property(feedback_label,"modulate:a",1.0,.18)

func _act(action: String, value: Variant=null) -> void:
	var before:int=session.cash()
	var before_kg:int=session.used()
	if session.apply_action(action,value):
		action_performed.emit(action,value)
		match action:
			"collect":_feedback("+ $%d  •  +%d kg loaded"%[session.cash()-before,session.used()-before_kg],GREEN)
			"discard":_feedback("− $%d  •  %d kg freed"%[before-session.cash(),before_kg-session.used()],accent)
			"rotate":_feedback("ALL SIGNALS MATCHED / NEXT STAGE" if session.unlocked else "SIGNAL MATCHED" if session.circuit[int(value)]==session.targets[int(value)] else "SYMBOL ROTATED",GREEN if session.unlocked or session.circuit[int(value)]==session.targets[int(value)] else accent)
			"interact":_feedback("DISPLAY READY" if int(session.stations[session.index].hits)==0 else "DISPLAY PROGRESS",GREEN if int(session.stations[session.index].hits)==0 else accent)
			"navigate":_feedback(session.stations[session.index].name.to_upper(),accent)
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
	bag_label.text="%d / %d KG   •   %d KG FREE"%[session.used(),session.capacity,session.capacity-session.used()]
	bag_meter.value=session.used()
	if session.remaining<=5.0 and not time_warning:
		time_warning=true
		var red:=Color("#ff8487")
		timer_label.add_theme_color_override("font_color",red)
		timer_bar.add_theme_stylebox_override("fill",_style(red,red))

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
