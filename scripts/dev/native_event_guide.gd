extends RefCounted
## One persistent, native placement guide, reserved above the interactive map.
## State is derived from the existing tool and draft; no authoring work per frame.
var panel: Panel
var title: Label
var instruction: Label
var hint: Label
var back: Button
var next: Button
var cancel: Button
var alternate: Button
var message:=""
var state_key:=""
var _editor:Node

func build(e) -> void:
	_editor=e
	panel=Panel.new()
	panel.name="EventPlacementGuide";e.root_ui.add_child(panel)
	var skin:=StyleBoxFlat.new()
	skin.bg_color=Color("#111f2e");skin.border_color=Color("#50d9ca")
	skin.set_border_width_all(1);skin.border_width_left=4
	skin.set_corner_radius_all(8);skin.set_content_margin_all(9)
	panel.add_theme_stylebox_override("panel",skin)
	var column:=Control.new();column.mouse_filter=Control.MOUSE_FILTER_IGNORE;panel.add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);column.offset_left=10;column.offset_right=-10;column.offset_top=7;column.offset_bottom=-7
	title=Label.new();title.name="EventGuideTitle";title.add_theme_color_override("font_color",Color("#68ede0"))
	title.add_theme_font_size_override("font_size",15);title.clip_text=true;column.add_child(title);_position_row(title,0,21)
	instruction=Label.new();instruction.name="EventGuideInstruction";instruction.add_theme_font_size_override("font_size",15)
	instruction.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;instruction.max_lines_visible=2;column.add_child(instruction);_position_row(instruction,23,67)
	hint=Label.new();hint.name="EventGuideHint";hint.add_theme_font_size_override("font_size",12)
	hint.add_theme_color_override("font_color",Color("#b4c4d8"));hint.clip_text=true;column.add_child(hint);_position_row(hint,68,84)
	var actions:=HBoxContainer.new();actions.add_theme_constant_override("separation",5);column.add_child(actions);_position_row(actions,87,116)
	back=e._btn("Back",actions,e._event_back);back.name="EventGuideBack"
	next=e._btn("Next",actions,e._event_next);next.name="EventGuideNext"
	alternate=e._btn("Add target",actions,e._event_alternate);alternate.name="EventGuideAlternate"
	cancel=e._btn("Cancel",actions,e._event_cancel_active);cancel.name="EventGuideCancel"
	for b in [back,next,alternate,cancel]:
		b.custom_minimum_size=Vector2(0,29);b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size",12)
	var primary:=StyleBoxFlat.new();primary.bg_color=Color("#23514f");primary.border_color=Color("#68ede0")
	primary.set_border_width_all(1);primary.set_corner_radius_all(6);primary.set_content_margin_all(5)
	next.add_theme_stylebox_override("normal",primary)
	panel.hide()

func _position_row(control:Control,top:float,bottom:float)->void:
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	control.offset_top=top;control.offset_bottom=bottom
	control.mouse_filter=Control.MOUSE_FILTER_IGNORE

func active(e) -> bool:
	return not e.event_placement.is_empty() or e.tool_name in ["draw_race","race_grid","race_checkpoint"]

func set_message(e,text:String) -> void:
	if not active(e):return
	message=text
	refresh(e,false)

func refresh(e,reset_message:bool=true) -> void:
	if not is_instance_valid(panel):return
	var show:=active(e)
	var changed:=panel.visible!=show
	panel.visible=show
	if is_instance_valid(e.event_status):e.event_status.visible=not show
	if not show:
		state_key="";message=""
		if changed:e._layout_workspace()
		return
	var state:Dictionary=e.event_placement
	var points:int=state.get("points",[]).size()
	var title_text:=""
	var text:=""
	var key:=""
	var can_back:=false
	var next_text:=""
	var alternate_text:=""
	var help:="Backspace back  •  Esc cancel  •  Wheel zoom / drag pan"
	if not state.is_empty():
		if state.action=="new":
			var robbery:bool=state.kind=="robbery"
			var stage:int=1 if points==0 else (2 if robbery and (points==1 or state.get("add_target",false)) else (3 if robbery else 2))
			title_text="%s  /  STEP %d OF %d"%[str(state.kind).to_upper()+" CONTRACT",stage,3 if robbery else 2]
			text="Click the contact location, or reuse an existing contact." if points==0 else ("Click robbery target %d."%points if stage==2 and robbery else "Click the drop-off to create the contract.")
			can_back=points>0
			if robbery and points>=2 and not state.get("add_target",false) and points<=16:alternate_text="+ Location"
			if robbery and state.get("add_target",false):next_text="Drop-off"
			key=str([state.action,state.kind,points,state.get("add_target",false)])
			if robbery and points>=2 and not state.get("add_target",false):help="%d target(s) • Backspace back • Esc cancel"% (points-1)
		else:
			title_text="EVENT LOCATION  /  PLACE"
			text="Click the map to place "+("the garage entrance." if state.action=="garage" else "the selected location.")
			key=str([state.action,state.get("kind","")])
	elif e.tool_name=="draw_race":
		var count:int=e.draft_points.size()
		var circuit:bool=e._option_value(e.race_editor.mode)=="circuit"
		var finish:bool=e.race_editor.placing_finish
		title_text="RACE ROUTE  /  STEP %d OF 3"%(1 if count==0 else 3 if finish else 2)
		text="Click a road to place the starting gate." if count==0 else ("Click a road to place the finish and save." if finish else "Click a road to place checkpoint %d, or finish."%count)
		can_back=count>0
		if finish:next_text="Continue gates"
		elif count>=(3 if circuit else 1):next_text="Finish circuit" if circuit else "Place finish"
		help="%d gate(s) • Enter saves • Backspace back • Esc cancel"%count
		key=str([e.tool_name,count,circuit,finish])
	else:
		title_text="RACE GRID  /  START POSITIONS" if e.tool_name=="race_grid" else "RACE ROUTE  /  INSERT CHECKPOINT"
		text="Click or drag the selected grid slot on the map." if e.tool_name=="race_grid" else "Click a road to add a checkpoint after the selected gate."
		next_text="Done";key=e.tool_name
		help="Changes save to draft • Ctrl+Z undo • Esc done"
	if key!=state_key:
		message="";state_key=key
	elif reset_message:message=""
	title.text=title_text
	var current:String=message if not message.is_empty() else text
	if instruction.text!=current:
		instruction.text=current
		e._footer_notice(current)
	panel.tooltip_text=instruction.text
	hint.text=help
	back.visible=can_back
	next.visible=not next_text.is_empty();next.text=next_text
	alternate.visible=not alternate_text.is_empty();alternate.text=alternate_text
	cancel.text="Done" if e.tool_name in ["race_grid","race_checkpoint"] else "Cancel"
	if e.tool_name in ["race_grid","race_checkpoint"]:next.hide()
	if changed:e._layout_workspace()
