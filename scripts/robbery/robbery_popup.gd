extends CanvasLayer
## One premium modal shell, six distinct abstract arcade boards. Only the
## deterministic session chooses valid actions, loot and time; UI is a view.
signal finished(fraction: float, elapsed: float)
signal action_performed(action: String, value: Variant)
const Session=preload("res://scripts/robbery/robbery_session.gd")
const Visuals=preload("res://scripts/robbery/robbery_visuals.gd")
const ORANGE=Color("#f5a44d")
const GREEN=Color("#91e0af")
const INK=Color("#f1f5f8")
const MUTED=Color("#aebbc6")
const DARK=Color("#10151c")
const PANEL=Color("#19222b")
const EDGES=Color("#384550")
const PROFILES={
	"generic":["COLLECTION RUN","TARGET MATCH",Color("#85b8f4")],
	"warehouse":["CARGO SORT","EXACT TOTAL",Color("#f3bb72")],
	"pawn":["COLLECTOR'S CACHE","MEMORY SEQUENCE",Color("#bda5fa")],
	"convenience":["QUICK COLLECTION","SEQUENCE SPRINT",Color("#79d9bc")],
	"jewelry":["GEM COLLECTION","SHAPE ALIGN",Color("#86d9ec")],
	"bank":["SIGNAL VAULT","PAIR MATCH",Color("#f1cb83")]
}
var accent:=ORANGE
var feedback_label:Label
var bag_meter:ProgressBar
var feedback_tween:Tween
var time_warning:=false
var loot_grid:GridContainer
var challenge_grid:GridContainer
var root_body:HBoxContainer
var exit_button:Button
var session=Session.new()
var root_panel:PanelContainer
var timer_label:Label
var timer_bar:ProgressBar
var score_label:Label
var bag_label:Label
var bag_title:Label
var content:VBoxContainer
var bag_items:FlowContainer
var bag_scroll:ScrollContainer
var bag_empty:Label
var work_scroll:ScrollContainer
var drop_panel:PanelContainer
var shade:ColorRect
var previous_pause:=false
var owns_pause:=false
var modal_active:=false
var refresh_pending:=false
var refresh_count:=0
var title_text:String
var _last_stage:=""
var _last_station:=-1

class LootTile extends Button:
	var popup
	var item_id:String
	var item_label:String
	func _get_drag_data(_at:Vector2)->Variant:
		if disabled or not popup.session.item_available(item_id):return null
		var preview:=Label.new()
		preview.text=item_label
		preview.add_theme_color_override("font_color",Color("#f5a44d"))
		set_drag_preview(preview)
		return {"robbery_item":item_id,"source":popup.get_instance_id()}

class BagDrop extends PanelContainer:
	var popup
	func _can_drop_data(_at:Vector2,data:Variant)->bool:
		return data is Dictionary and data.get("source")==popup.get_instance_id() and popup.session.item_available(str(data.get("robbery_item","")))
	func _drop_data(_at:Vector2,data:Variant)->void:
		popup.take(str(data.robbery_item))

func start(offer:Dictionary,maximum_cash:int,seed_value:int,crew_factor:float,location:String,pause_world:bool=true,cargo_kg:int=0)->bool:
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

func _style(fill:Color,edge:Color,radius:int=8,margin:float=8.0,border:int=1)->StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=fill;style.border_color=edge
	style.set_border_width_all(border);style.set_corner_radius_all(radius)
	style.set_content_margin_all(margin)
	return style

func _label(parent:Node,value:String,font_size:int=16,color:Color=INK,wrap:bool=false)->Label:
	var label:=Label.new()
	label.text=value
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",color)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _compact_label(parent:Node,value:String,font_size:int,color:Color)->Label:
	var label:=_label(parent,value,font_size,color)
	label.clip_text=true
	label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	return label

func _skin_button(button:Button,highlight:bool=false,tile:bool=false,chosen:bool=false)->void:
	var base:=Color("#27323e")
	var edge:=EDGES
	if highlight:base=Color("#364638");edge=accent
	if chosen:base=Color("#254137");edge=GREEN
	for mode in ["normal","hover","pressed","disabled"]:
		var fill:=base
		var outline:=edge
		if mode=="hover":fill=base.lightened(.14);outline=accent
		elif mode=="pressed":fill=base.darkened(.18);outline=accent
		elif mode=="disabled":
			fill=Color("#18232a") if not chosen else Color("#233c32")
			outline=EDGES if not chosen else GREEN.darkened(.2)
		button.add_theme_stylebox_override(mode,_style(fill,outline,8,6,2 if chosen else 1))
	button.add_theme_stylebox_override("focus",_style(Color(0,0,0,0),Color("#f6e6be"),8,6,2))
	for theme in ["font_color","font_hover_color","font_pressed_color","font_focus_color","font_disabled_color"]:
		button.add_theme_color_override(theme,Color(0,0,0,0) if tile else (MUTED if theme=="font_disabled_color" else INK))
	button.add_theme_font_size_override("font_size",16)
	button.clip_text=true

func _button(parent:Node,value:String,action:Callable,key:String="",highlight:bool=false)->Button:
	var button:=Button.new()
	button.text=value
	button.custom_minimum_size.y=42
	_skin_button(button,highlight)
	if not key.is_empty():button.name=key
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _meter(parent:Node,maximum:float,tint:Color,height:float,track:Color=Color("#2b353e"))->ProgressBar:
	var meter:=ProgressBar.new()
	meter.max_value=maxf(1.0,maximum)
	meter.show_percentage=false
	meter.custom_minimum_size.y=height
	meter.add_theme_stylebox_override("background",_style(track,track,3,0,0))
	meter.add_theme_stylebox_override("fill",_style(tint,tint,3,0,0))
	parent.add_child(meter)
	return meter

func _row(parent:Node,spacing:int=10)->HBoxContainer:
	var row:=HBoxContainer.new()
	row.add_theme_constant_override("separation",spacing)
	parent.add_child(row)
	return row

func _column(parent:Node,spacing:int=6)->VBoxContainer:
	var col:=VBoxContainer.new()
	col.add_theme_constant_override("separation",spacing)
	parent.add_child(col)
	return col

func _panel(parent:Node,fill:Color,edge:Color,margin:float=12.0)->PanelContainer:
	var panel:=PanelContainer.new()
	panel.add_theme_stylebox_override("panel",_style(fill,edge,8,margin))
	parent.add_child(panel)
	return panel

func _divider(parent:Node,color:Color,height:float=1.0)->void:
	var line:=ColorRect.new()
	line.color=color
	line.custom_minimum_size.y=height
	line.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)

func _build()->void:
	shade=ColorRect.new()
	shade.color=Color(.015,.022,.029,.91)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center:=CenterContainer.new()
	center.mouse_filter=Control.MOUSE_FILTER_IGNORE
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_panel=PanelContainer.new()
	root_panel.name="RobberyModal"
	var shell:=_style(DARK,Color("#56646f"),12,18,1)
	shell.shadow_color=Color(0,0,0,.65);shell.shadow_size=12
	root_panel.add_theme_stylebox_override("panel",shell)
	center.add_child(root_panel)
	var layout:=_column(root_panel,9)
	var title:=_row(layout,14)
	var identity:=_column(title,2)
	identity.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(identity,str(PROFILES[session.tier][1])+"   /   ARCADE COLLECTION",13,accent)
	var heading:=_compact_label(identity,str(PROFILES[session.tier][0]),29,INK)
	heading.add_theme_constant_override("outline_size",0)
	var loc:=_column(title,3)
	loc.custom_minimum_size.x=270
	var location_tag:=_label(loc,"LOCATION",12,MUTED)
	location_tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	var location:=_compact_label(loc,title_text.to_upper(),17,INK)
	location.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	location.tooltip_text=title_text
	_divider(layout,accent,2)
	# Retain one-line exact cash, time and percent, including high stakes.
	var header:=_row(layout,10)
	timer_label=_label(header,"",22,accent)
	timer_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	score_label=_label(header,"",20,GREEN)
	score_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	timer_bar=_meter(layout,session.seconds,accent,7)
	root_body=_row(layout,12)
	root_body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var workbench:=_panel(root_body,PANEL,EDGES,13)
	workbench.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	work_scroll=ScrollContainer.new()
	work_scroll.name="WorkbenchScroll"
	work_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	work_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	work_scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	work_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	workbench.add_child(work_scroll)
	content=_column(work_scroll,8)
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var drop:=BagDrop.new()
	drop.popup=self
	drop_panel=drop
	drop.custom_minimum_size.x=292
	drop.add_theme_stylebox_override("panel",_style(Color("#172720"),Color("#395d49"),8,13))
	root_body.add_child(drop)
	var bag_layout:=_column(drop,8)
	_label(bag_layout,"CARGO BAY",22,GREEN)
	_label(bag_layout,"VEHICLE CAPACITY",12,MUTED)
	bag_label=_label(bag_layout,"",17,INK)
	bag_meter=_meter(bag_layout,session.capacity,GREEN,8,Color("#314238"))
	_divider(bag_layout,Color("#355144"))
	bag_title=_label(bag_layout,"COLLECTED ITEMS",13,GREEN)
	bag_empty=_label(bag_layout,"Cargo is empty.\nCollect items after the challenge.",15,MUTED)
	bag_scroll=ScrollContainer.new()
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
	_label(bag_layout,"CLICK COLLECTED ITEM\nTO RETURN",12,MUTED)
	feedback_label=_compact_label(layout,"READY  •  "+str(PROFILES[session.tier][1]),16,accent)
	var footer:=_row(layout,12)
	var shortcuts:=_compact_label(footer,"TAB / FOCUS   ·   ENTER / SELECT   ·   ESC / FINISH",14,MUTED)
	shortcuts.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	exit_button=_button(footer,"FINISH COLLECTION   ›",_finish,"Finish",true)
	exit_button.custom_minimum_size=Vector2(246,44)
	get_viewport().size_changed.connect(_layout_modal)
	_layout_modal()
	_refresh()
	var initial_focus:=_primary_focus()
	if is_instance_valid(initial_focus):initial_focus.grab_focus.call_deferred()

func _layout_modal()->void:
	if not is_instance_valid(root_panel):return
	var view:=get_viewport().get_visible_rect().size
	var pixels:=Vector2(get_window().size)
	var compact:=pixels.x<1120 or pixels.y<700
	# Wide centered card, near-full physical small screen to retain readable
	# controls. The scrollable board/cargo keep footer/time always visible.
	var extent:=Vector2(minf(view.x-32.0,1360.0 if compact else 1260.0),minf(view.y-28.0,842.0 if compact else 790.0))
	drop_panel.custom_minimum_size.x=minf(292.0,maxf(245.0,extent.x*.23))
	root_panel.custom_minimum_size=extent

func _schedule_refresh()->void:
	if refresh_pending:return
	refresh_pending=true
	call_deferred("_refresh")

func _clear_children(parent:Node)->void:
	for child in parent.get_children():
		parent.remove_child(child);child.queue_free()

func _station_navigation()->void:
	var nav:=_row(content,6)
	for i in session.stations.size():
		var station:Dictionary=session.stations[i]
		var open:=int(station.hits)==0
		var tab:=_button(nav,"%02d  %s"%[i+1,"OPEN" if open else "PUZZLE"],_navigate_to.bind(i),"Station%d"%i,i==session.index)
		tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.y=36
		tab.tooltip_text=str(station.name)
		if i==session.index:
			tab.disabled=true
			# Active location remains high-contrast even though switching
			# to the same station is not a meaningful action.
			tab.add_theme_stylebox_override("disabled",_style(Color("#31404a"),accent,6,5,2))
			tab.add_theme_color_override("font_disabled_color",INK)

func _refresh()->void:
	refresh_pending=false
	if not is_instance_valid(content) or session.ended:return
	refresh_count+=1
	var prior_focus:=get_viewport().gui_get_focus_owner()
	var previous_key:=str(prior_focus.name) if is_instance_valid(prior_focus) else ""
	var view:Dictionary=session.challenge_view()
	var phase:=str(view.get("phase","complete"))
	var stage:="loot" if phase=="complete" else "challenge"
	var switched:bool=stage!=_last_stage or session.index!=_last_station
	_last_stage=stage;_last_station=session.index
	_clear_children(content);_clear_children(bag_items)
	loot_grid=null;challenge_grid=null
	if session.unlocked:_station_navigation()
	if stage=="challenge":_challenge_board(view)
	else:_loot_board()
	for item in session.bag:
		var entry:=_button(bag_items,"%s  ·  %d KG  ×"%[item.name,item.weight_kg],_discard.bind(str(item.id)),"Bag"+str(item.id).replace(":","_"),true)
		entry.custom_minimum_size=Vector2(239,37)
		entry.tooltip_text="Return %s (%d kg)"%[item.name,item.weight_kg]
	bag_empty.visible=session.bag.is_empty()
	bag_title.text="COLLECTED ITEMS  /  %02d"%session.bag.size()
	if switched:work_scroll.scroll_vertical=0
	# Keep focus on the same logical slot where it remains actionable.
	# Otherwise choose the first available puzzle/item or Finish.
	if not previous_key.is_empty() or switched:
		var next_focus:=root_panel.find_child(previous_key,true,false) as Button if not previous_key.is_empty() else null
		if not is_instance_valid(next_focus) or next_focus.disabled:
			next_focus=_primary_focus()
		if is_instance_valid(next_focus):next_focus.grab_focus.call_deferred()
		elif is_instance_valid(exit_button):exit_button.grab_focus.call_deferred()
	_update_readout()

func _challenge_board(view:Dictionary)->void:
	var kind:=str(view.get("kind",session.tier))
	var heading:=_row(content,6)
	var step:=_label(heading,"01 / ARCADE CHALLENGE",13,accent)
	step.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var progress:=int(view.get("progress",0))
	var target:=int(view.get("target",1))
	var counter:="TOTAL" if kind=="warehouse" else "PAIRS" if kind=="bank" else "MATCHED" if kind in ["generic","jewelry"] else "STEPS"
	var progress_label:=_label(heading,"%d / %d %s"%[progress,target,counter],13,accent)
	progress_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	_label(content,str(view.get("title","COLLECTION CHALLENGE")).to_upper(),25,INK)
	_label(content,str(view.get("instruction","Select the matching abstract tile.")),17,MUTED,true)
	var track:=_meter(content,target,accent,5)
	track.value=progress
	var sequence:Array=view.get("sequence",[])
	match kind:
		"generic":
			_target_tray(sequence)
		"convenience":
			_sequence_tray(sequence,target,progress,false,"FOLLOW THIS SEQUENCE")
		"warehouse":
			_sum_tray(int(view.get("value",progress)),int(view.get("goal",target)))
		"jewelry":
			_label(content,"CURRENT SHAPE  →  TARGET SHAPE",13,accent)
		"pawn":
			_sequence_tray(sequence,target,progress,str(view.get("phase",""))=="input","MEMORIZE THEN PRESS READY" if str(view.get("phase",""))=="reveal" else "REPEAT FROM MEMORY")
		"bank":
			_label(content,"FIND TWO IDENTICAL SHAPES",13,accent)
	var tiles:Array=view.get("tiles",[])
	var field_panel:=_panel(content,Color("#121d26"),accent.darkened(.65),5)
	field_panel.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var field:=Visuals.StageField.new()
	field.accent=accent;field.kind=kind
	field_panel.add_child(field)
	var centered:=CenterContainer.new()
	centered.mouse_filter=Control.MOUSE_FILTER_IGNORE
	field_panel.add_child(centered)
	challenge_grid=GridContainer.new()
	challenge_grid.name="ChallengeGrid"
	challenge_grid.columns=4 if kind in ["bank","pawn","convenience"] else 5 if kind=="warehouse" else 3
	challenge_grid.add_theme_constant_override("h_separation",9)
	challenge_grid.add_theme_constant_override("v_separation",9)
	centered.add_child(challenge_grid)
	for raw in tiles:
		var tile:Dictionary=raw
		if kind=="pawn" and int(tile.id)==6:
			var ready:=_button(content,"READY   /   START MEMORY ROUND   ›",_challenge.bind(6),"Challenge6",true)
			ready.custom_minimum_size.y=52
			ready.disabled=bool(tile.get("disabled",false))
			continue
		_challenge_tile(challenge_grid,tile,kind,sequence)

func _token(parent:Node,symbol:int,extent:Vector2,dial:bool=false,muted:bool=false,hidden:bool=false)->Control:
	var token:=Visuals.Token.new()
	token.symbol=symbol;token.accent=accent
	token.dial=dial;token.muted=muted;token.hidden_card=hidden
	token.custom_minimum_size=extent
	parent.add_child(token)
	return token

func _target_tray(sequence:Array)->void:
	if sequence.is_empty():return
	var tray:=_panel(content,Color("#1f2d39"),accent.darkened(.45),8)
	var row:=_row(tray,10)
	_token(row,int(sequence[0]),Vector2(54,54))
	var identity:=_column(row,2)
	identity.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(identity,"TARGET SYMBOL",12,MUTED)
	_label(identity,Visuals.SYMBOL_NAMES[posmod(int(sequence[0]),6)],21,INK)
	_label(row,"SELECT EVERY MATCH",14,accent)

func _sequence_tray(sequence:Array,target:int,progress:int,hidden:bool,title:String)->void:
	var tray:=_panel(content,Color("#202b36"),accent.darkened(.45),8)
	var row:=_row(tray,10)
	var caption:=_column(row,2)
	caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(caption,title,13,accent)
	_label(caption,"STEP %02d / %02d"%[mini(progress+1,target),target],18,INK)
	for i in target:
		var done:=i<progress
		var active:=i==progress
		var slot:=_panel(row,Color("#244033") if done else Color("#152029"),GREEN if done else accent if active else EDGES,2)
		slot.custom_minimum_size=Vector2(76,65)
		var symbol:=int(sequence[i]) if not hidden and i<sequence.size() else -1
		if hidden and done:
			var tick:=_label(slot,"✓",21,GREEN)
			tick.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
			tick.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		else:_token(slot,symbol,Vector2(66,55),false,done,hidden)

func _sum_tray(value:int,goal:int)->void:
	var tray:=_panel(content,Color("#2b2924"),accent.darkened(.42),10)
	var row:=_row(tray,10)
	var col:=_column(row,2)
	col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(col,"SELECTED TOTAL",12,MUTED)
	_label(col,"%02d / %02d"%[value,goal],30,accent)
	var gauge:=_column(row,5)
	gauge.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(gauge,"EXACT TOTAL REQUIRED",13,INK)
	_meter(gauge,goal,accent,10).value=value

func _inner(button:Button,margin:float=8.0)->VBoxContainer:
	var col:=VBoxContainer.new()
	col.mouse_filter=Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation",2)
	button.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left=margin;col.offset_right=-margin
	col.offset_top=margin;col.offset_bottom=-margin
	return col

func _challenge_tile(parent:GridContainer,tile:Dictionary,kind:String,sequence:Array)->void:
	var id:=int(tile.id)
	var selected:=bool(tile.get("selected",false))
	var disabled:=bool(tile.get("disabled",false))
	var symbol:=int(tile.get("symbol",-1))
	var button:=Button.new()
	button.name="Challenge%d"%id
	button.text=str(tile.get("label","Tile %d"%(id+1)))
	button.tooltip_text=button.text
	button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var tile_height:float={"generic":124.0,"bank":148.0,"convenience":186.0,"warehouse":183.0,"jewelry":194.0,"pawn":154.0}.get(kind,120.0)
	var tile_width:float={"generic":174.0,"bank":146.0,"convenience":164.0,"warehouse":135.0,"jewelry":238.0,"pawn":155.0}.get(kind,140.0)
	button.custom_minimum_size=Vector2(tile_width,tile_height)
	button.disabled=disabled
	_skin_button(button,false,true,selected)
	parent.add_child(button)
	button.pressed.connect(_challenge.bind(id))
	var body:=_inner(button,7)
	var top:=_row(body,4)
	top.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var number:=_label(top,"%02d"%(id+1),14,MUTED)
	number.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	if selected:_label(top,"✓" if disabled else "●",15,GREEN)
	if kind=="warehouse":
		var value:=_label(body,str(tile.label),50,accent if not selected else GREEN)
		value.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		value.size_flags_vertical=Control.SIZE_EXPAND_FILL
		value.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		var caption:=_label(body,"SELECTED" if selected else "ADD TO TOTAL",14,GREEN if selected else MUTED)
		caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		return
	if kind=="jewelry":
		var pair:=_row(body,5)
		pair.mouse_filter=Control.MOUSE_FILTER_IGNORE
		pair.size_flags_vertical=Control.SIZE_EXPAND_FILL
		var current:=_token(pair,symbol,Vector2(84,103),true)
		current.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var arrow:=_label(pair,"→",20,MUTED)
		arrow.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		var target_symbol:=int(sequence[id]) if id<sequence.size() else -1
		var target_icon:=_token(pair,target_symbol,Vector2(76,98),true)
		target_icon.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var alignment:=_label(body,"ALIGNED" if selected else "TURN SHAPE",15,GREEN if selected else accent)
		alignment.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		return
	var icon:=_token(body,symbol,Vector2(72,64),false,disabled and not selected,kind=="bank" and symbol<0)
	icon.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	icon.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var label_text:="MATCHED" if kind=="generic" and selected and disabled else str(tile.label).to_upper()
	if kind=="bank" and symbol<0:label_text="HIDDEN"
	var caption:=_compact_label(body,label_text,16,GREEN if selected else INK if symbol>=0 else MUTED)
	caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func _loot_board()->void:
	var station:Dictionary=session.stations[session.index]
	var heading:=_row(content,8)
	var step:=_label(heading,"02 / COLLECTION",13,GREEN)
	step.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(heading,"%02d ITEMS AVAILABLE"%station.items.size(),13,GREEN)
	_label(content,str(station.name).to_upper(),25,INK)
	_label(content,"Challenge cleared. Compare value and weight, then collect or drag into cargo.",16,MUTED,true)
	loot_grid=GridContainer.new()
	loot_grid.name="LootGrid"
	loot_grid.columns=3
	loot_grid.add_theme_constant_override("h_separation",9)
	loot_grid.add_theme_constant_override("v_separation",9)
	content.add_child(loot_grid)
	for item in station.items:
		_loot_tile(item)
	if station.items.is_empty():_label(content,"COLLECTION COMPLETE   ·   CHOOSE ANOTHER STATION",17,GREEN,true)

func _loot_tile(item:Dictionary)->void:
	var tile:=LootTile.new()
	tile.popup=self;tile.item_id=str(item.id)
	tile.name="Loot"+str(item.id).replace(":","_")
	var item_value:=floori(float(session.max_cash)*float(item.points)/float(session.max_points))
	var weight:="%d KG"%int(item.weight_kg)
	tile.item_label=str(item.name)+"  /  $"+str(item_value)+"  /  "+weight
	tile.text=tile.item_label
	tile.disabled=not session.item_available(tile.item_id) or session.used()+int(item.weight_kg)>session.capacity
	tile.custom_minimum_size=Vector2(150,170)
	tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_skin_button(tile,false,true)
	tile.tooltip_text=tile.item_label+("  /  Not enough cargo space" if tile.disabled else "  /  Collect")
	tile.pressed.connect(take.bind(tile.item_id))
	loot_grid.add_child(tile)
	var col:=_inner(tile,9)
	var art_panel:=_panel(col,Color("#18252c"),Color("#34434d"),0)
	art_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	art_panel.custom_minimum_size.y=94
	var texture:=Visuals.loot_texture(item)
	if is_instance_valid(texture):
		var picture:=TextureRect.new()
		picture.texture=texture
		picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
		if tile.disabled:picture.modulate=Color(.65,.7,.72)
		art_panel.add_child(picture)
	else:
		var fallback:=Visuals.LootFallback.new()
		fallback.art=str(item.get("art","box"))
		art_panel.add_child(fallback)
	var name_label:=_compact_label(col,str(item.name),18,INK if not tile.disabled else MUTED)
	name_label.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var bottom:=_row(col,5)
	bottom.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var amount:=_compact_label(bottom,"$%d"%item_value,20,GREEN if not tile.disabled else MUTED)
	amount.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_label(bottom,weight,16,ORANGE if tile.disabled else MUTED)
	if tile.disabled:
		var warning:=_label(art_panel,"CAPACITY LIMIT",12,ORANGE)
		warning.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		warning.vertical_alignment=VERTICAL_ALIGNMENT_BOTTOM
		warning.add_theme_color_override("font_outline_color",DARK)
		warning.add_theme_constant_override("outline_size",4)

func _primary_focus()->Button:
	var grid:GridContainer=challenge_grid if is_instance_valid(challenge_grid) else loot_grid
	if is_instance_valid(grid):
		var tile:=_first_available(grid)
		if is_instance_valid(tile):return tile
	var ready:=root_panel.find_child("Challenge6",true,false) as Button
	if is_instance_valid(ready) and not ready.disabled:return ready
	return _first_available(content)

func _first_available(node:Node)->Button:
	for child in node.get_children():
		if child is Button and not child.disabled:return child
		var found:=_first_available(child)
		if is_instance_valid(found):return found
	return null

func _navigate_to(target:int)->void:
	# Existing one-step authoritative replay protocol.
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
	feedback_tween.tween_property(feedback_label,"modulate:a",.65,.15)
	feedback_tween.tween_property(feedback_label,"modulate:a",1.0,.15)

func _act(action:String,value:Variant=null)->void:
	var before:int=session.cash()
	var before_kg:int=session.used()
	var before_time:float=session.remaining
	if session.apply_action(action,value):
		action_performed.emit(action,value)
		match action:
			"collect":_feedback("+ $%d  •  +%d kg loaded"%[session.cash()-before,session.used()-before_kg],GREEN)
			"discard":_feedback("− $%d  •  %d kg freed"%[before-session.cash(),before_kg-session.used()],accent)
			"challenge":
				var view:Dictionary=session.challenge_view()
				var clear:=str(view.get("phase",""))=="complete"
				var penalty:bool=session.remaining<before_time
				var hint:=str(view.get("hint",""))
				_feedback("CHALLENGE CLEARED  •  COLLECT ITEMS" if clear else hint.to_upper() if not hint.is_empty() else "CHALLENGE PROGRESS",GREEN if clear else Color("#ffc08e") if penalty else accent)
			"navigate":_feedback(session.stations[session.index].name.to_upper(),accent)
		_schedule_refresh()

func _challenge(id:int)->void:
	_act("challenge",id)

func _navigate(delta:int)->void:
	_act("navigate",delta)

func take(id:String)->void:
	_act("collect",id)

func _discard(id:String)->void:
	_act("discard",id)

func _update_readout()->void:
	if not is_instance_valid(timer_label):return
	var timer_text:="TIME  %.1fs"%session.remaining
	if timer_label.text!=timer_text:timer_label.text=timer_text
	timer_bar.value=session.remaining
	var value_text:="$%d / $%d  •  %d%%"%[session.cash(),session.max_cash,roundi(session.fraction()*100.0)]
	if score_label.text!=value_text:score_label.text=value_text
	var kg_text:="%d / %d KG LOADED\n%d KG FREE"%[session.used(),session.capacity,session.capacity-session.used()]
	if bag_label.text!=kg_text:bag_label.text=kg_text
	bag_meter.value=session.used()
	if session.remaining<=5.0 and not time_warning:
		time_warning=true
		var red:=Color("#ff8487")
		timer_label.add_theme_color_override("font_color",red)
		timer_bar.add_theme_stylebox_override("fill",_style(red,red,3,0,0))

func _process(dt:float)->void:
	if not modal_active or session.ended:return
	if session.tick(dt):
		_finish();return
	_update_readout()

func _input(event:InputEvent)->void:
	if modal_active and event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_finish()

func _finish()->void:
	if session.ended:return
	var elapsed:float=session.seconds-session.remaining
	var result:float=session.finish()
	_release_pause()
	finished.emit(result,elapsed)
	queue_free()

func cancel()->void:
	session.ended=true
	_release_pause()
	queue_free()

func _release_pause()->void:
	modal_active=false
	if owns_pause:
		owns_pause=false
		if is_inside_tree():get_tree().paused=previous_pause

func _exit_tree()->void:
	_release_pause()
