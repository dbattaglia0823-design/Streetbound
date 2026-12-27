extends RefCounted
## Per-race routes and starting slots share native world-editor undo and saved data.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const SelectionMetadata=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const OnlineRewards=preload("res://scripts/network/online_race_rewards.gd")
const VehicleOwnership=preload("res://scripts/vehicle/vehicle_ownership.gd")
var panel: VBoxContainer
var grid_edit_fields: VBoxContainer
var route_edit_fields: VBoxContainer
var objective_index: SpinBox
var objective_layer: SpinBox
var objective_stamp:=""
var race_list: OptionButton
var title: LineEdit
var mode: OptionButton
var competition: OptionButton
var laps: SpinBox
var required_level: SpinBox
var radius: SpinBox
var start_radius: SpinBox
var time_limit: SpinBox
var opponents: SpinBox
var formation: OptionButton
var grid_slot: OptionButton
var slot_rotation: SpinBox
var editing_id:=""
var placing_finish:=false
var gate_controls: VBoxContainer
var gate_step: Label
var checkpoint_gate_button: Button
var finish_gate_button: Button
var grid_race_id:=""
var updating:=false
var list_stamp:=-1
var slots_stamp:=""
# The compact sidebar is for route work; this separate window edits one
# placed race as a transaction, without committing partial form changes.
var edit_button: Button
var direct_shape_button:Button
var dialog: AcceptDialog
var dialog_race_id:=""
var dialog_name: LineEdit
var dialog_type: OptionButton
var dialog_laps: SpinBox
var dialog_radius: SpinBox
var dialog_start_radius: SpinBox
var dialog_time_limit: SpinBox
var dialog_opponents: SpinBox
var dialog_formation: OptionButton
var dialog_cash: SpinBox
var dialog_driver_xp: SpinBox
var dialog_car_xp: SpinBox
var dialog_tabs: TabContainer
var multiplayer_rewards_button: Button
var online_use_custom: CheckBox
var online_cash: SpinBox
var online_driver_xp: SpinBox
var online_car_xp: SpinBox
var online_part_chance: SpinBox
var online_preview: Label
var pool_search: LineEdit
const RoadParts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
var pool_class:OptionButton
var entry_class:OptionButton
var stock_grades:Dictionary={}

func _grade(entry:Dictionary) -> String:
	var id:=str(entry.id)
	if not stock_grades.has(id):
		stock_grades[id]=RoadParts.rating(Catalog.make_configuration(entry))["class"]
	return str(stock_grades[id])

func _add_eligible_class() -> void:
	var chosen:=entry_class.get_item_text(entry_class.selected)
	var ids:=_career_car_ids.duplicate()
	for entry in Catalog.all():
		if _grade(entry)==chosen and not ids.has(str(entry.id)):ids.append(str(entry.id))
	if ids.size()>128:
		dialog_message.text="Select at most 128 eligible models. Clear the list to allow every car."
		return
	_career_car_ids.assign(ids)
	for i in career_require_cars.item_count:
		if ids.has(career_require_cars.get_item_metadata(i)):career_require_cars.select(i,false)

var pool_brand: OptionButton
var pool_type: OptionButton
var pool_sort: OptionButton
var pool_selected_only: CheckBox
var pool_actions: HBoxContainer
var pool_list: ItemList
var pool_summary: Label
var dialog_message: Label
var dialog_save_button: Button
var selected_pool: Array[String]=[]
var pool_syncing:=false
var career_category: OptionButton
const LootControls=preload("res://scripts/dev/loot_controls.gd")
var loot_ui:LootControls
## Legacy map tier is retained for prize/loot calculations, not AI difficulty.
var legacy_difficulty: String="rookie"
var career_level: SpinBox
var career_car_level: SpinBox
var career_repeatable: CheckBox
var career_first_cash: SpinBox
var career_first_driver_xp: SpinBox
var career_first_car_xp: SpinBox
var career_heat: SpinBox
var career_escape: SpinBox
var career_entry_fee: SpinBox
var career_street_rep: SpinBox
var career_required_rep: SpinBox
var career_require_cars: ItemList
var career_prerequisites: ItemList
var _career_car_ids: Array[String]=[]
var _career_race_ids: Array[String]=[]
func build(e,parent: Node) -> void:
	e._btn("Races & contracts",parent,e.open_event_browser).tooltip_text="Browse named races and contracts."
	panel=VBoxContainer.new();parent.add_child(panel)
	var heading:=Label.new();heading.text="RACE SETUP";panel.add_child(heading)
	race_list=OptionButton.new();race_list.fit_to_longest_item=false;panel.add_child(race_list)
	race_list.item_selected.connect(func(index):
		if updating:return
		var id:=str(race_list.get_item_metadata(index))
		if id.is_empty():begin_route(e);return
		e._event_focus(id,0))
	edit_button=e._btn("Edit Race...",panel,func():open_selected(e))
	edit_button.tooltip_text="Open the full editor for the selected placed race, enemy vehicle pool, race format and rewards."
	objective_index=e._number(panel,"Gate # (1 = start)",1,100,1)
	objective_index.name="GateShapeObjective"
	objective_index.step=1
	objective_index.tooltip_text="Choose 1 for start/finish or select another checkpoint; clicking a gate on the map also selects its number."
	direct_shape_button=e._btn("Edit shape on map",panel,func():begin_gate_shape(e))
	direct_shape_button.name="EditGateShapeOnMap"
	direct_shape_button.tooltip_text="Edit the selected start or checkpoint directly on the terrain canvas."
	title=LineEdit.new();title.placeholder_text="Race name";title.text="New race";title.max_length=80;panel.add_child(title)
	mode=e._options(panel,"Route format",["sprint","circuit"])
	competition=e._options(panel,"Race type",["ai_race","time_trial"])
	competition.set_item_text(0,"Race vs AI")
	competition.set_item_text(1,"Time trial (solo)")
	required_level=e._number(panel,"Required driver level (1 = unlocked)",1,100,1)
	required_level.step=1
	required_level.tooltip_text="Players below this driver level cannot start this race in solo career. Level 1 has no level lock."
	laps=e._number(panel,"Laps",1,20,1)
	radius=e._number(panel,"Default gate circle radius m",4,60,16)
	start_radius=e._number(panel,"Default start circle radius m",3,30,8)
	time_limit=e._number(panel,"Limit sec (0=none)",0,7200,0)
	var grid_label:=Label.new();grid_label.text="STARTING GRID";panel.add_child(grid_label)
	opponents=e._number(panel,"AI opponents",1,Grid.MAX_RIVALS,2)
	opponents.step=1
	formation=e._options(panel,"Formation",Grid.FORMATIONS)
	gate_controls=VBoxContainer.new();panel.add_child(gate_controls)
	gate_step=Label.new();gate_step.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;gate_controls.add_child(gate_step)
	checkpoint_gate_button=e._btn("Continue checkpoints",gate_controls,func():select_checkpoint_gate(e))
	finish_gate_button=e._btn("Place finish marker",gate_controls,func():select_finish_gate(e))
	grid_edit_fields=VBoxContainer.new();panel.add_child(grid_edit_fields)
	grid_slot=OptionButton.new();grid_slot.tooltip_text="Select the player or a specific AI grid slot to move.";grid_edit_fields.add_child(grid_slot)
	slot_rotation=e._number(grid_edit_fields,"Facing °",-180,180,0)
	slot_rotation.step=1
	e._btn("Place grid slot on map",grid_edit_fields,func():begin_grid(e)).tooltip_text="Click the map to place the chosen player or AI starting position. Drag an existing grid marker to move it."
	e._btn("Auto-arrange grid",grid_edit_fields,func():auto_grid(e)).tooltip_text="Reset all positions to the selected formation behind/alongside the route start."
	route_edit_fields=VBoxContainer.new();panel.add_child(route_edit_fields)
	e._btn("Add checkpoint",route_edit_fields,func():begin_checkpoint(e)).tooltip_text="Select a gate then click a road to insert the next checkpoint in that order. A sprint keeps its finish last."
	objective_layer=e._number(route_edit_fields,"Objective road layer (6 m)",-2,2,0)
	objective_layer.step=1
	objective_index.value_changed.connect(func(_value: float)->void:
		_sync_objective_layer(e)
		if not updating and not e.gate_shape_edit.active and not e.authoring.race_at_id(e.source_id).is_empty():
			e.source_anchor=int(objective_index.value)-1
			e.gizmos.selected_anchor_index=e.source_anchor
			e.gizmos.queue_redraw())
	e._btn("Apply objective layer",route_edit_fields,func():apply_objective_layer(e))
	e._btn("Advanced shape board…",route_edit_fields,func():open_gate_shape(e)).tooltip_text="Optional local drawing board; the same shape can be edited on the map."
	e._btn("Move checkpoint earlier",route_edit_fields,func():shift_checkpoint(e,-1))
	e._btn("Move checkpoint later",route_edit_fields,func():shift_checkpoint(e,1))
	e._btn("Redraw race route",route_edit_fields,func():begin_route(e,e.source_id if not e.authoring.race_at_id(e.source_id).is_empty() else ""))
	var help:=Label.new();help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	help.text="Race markers are part of the race and automatically linked. Place the start, any checkpoints, and the finish using the race controls. Circuits finish back at the start. Select any saved gate to edit its race."
	help.add_theme_font_size_override("font_size",11);panel.add_child(help)
	title.text_submitted.connect(func(_value):commit_settings(e))
	title.focus_exited.connect(func():commit_settings(e))
	mode.item_selected.connect(func(_index):commit_settings(e))
	competition.item_selected.connect(func(_index):change_competition(e))
	formation.item_selected.connect(func(_index):commit_settings(e))
	for spin in [laps,radius,start_radius,time_limit,opponents,required_level]:spin.value_changed.connect(func(_value):commit_settings(e))
	grid_slot.item_selected.connect(func(_index):_sync_rotation(e))
	slot_rotation.value_changed.connect(func(_value):commit_grid_rotation(e))
	panel.visible=false
	_build_dialog(e)
func settings(e) -> Dictionary:
	return {"name":title.text.strip_edges(),"mode":e._option_value(mode),"laps":int(laps.value) if e._option_value(mode)=="circuit" else 1,
		"required_player_level":int(required_level.value),
		"checkpoint_radius":radius.value,"start_radius":start_radius.value,"time_limit":time_limit.value,
		"opponent_count":0 if e._option_value(competition)=="time_trial" else maxi(1,int(opponents.value)),
		"formation":e._option_value(formation),
		"race_kind":"circuit" if e._option_value(mode)=="circuit" else ("time_trial" if e._option_value(competition)=="time_trial" else "point_to_point")}
func minimum_points(e) -> int:return 3 if e._option_value(mode)=="circuit" else 2
func begin_route(e,id: String="") -> void:
	if e._editing_locked() or not e.source_ready:return
	placing_finish=false
	if is_instance_valid(e.event_tabs):e.event_tabs.current_tab=0
	e._choose_tool("draw_race");editing_id=id
	e.open_event_browser()
	# New routes start unlocked; redrawing a saved race retains its gate.
	var prior: Dictionary=e.authoring.race_at_id(id) if not id.is_empty() else {}
	required_level.set_value_no_signal(float(prior.get("required_player_level",1)))
	e._notice("Place the START marker on a road. Then place checkpoints and choose Place finish marker.")
func select_checkpoint_gate(e) -> void:
	if e.tool_name!="draw_race" or e.draft_points.is_empty():return
	placing_finish=false
	e._update_context_panels()
	e._notice("Click a road to place the next checkpoint marker.")

func select_finish_gate(e) -> void:
	if e.tool_name!="draw_race" or e.draft_points.is_empty():return
	if e._option_value(mode)=="circuit":
		if e.draft_points.size()<3:return
		e._finish_shape()
		return
	placing_finish=true
	e._update_context_panels()
	e._notice("Click a road to place the finish marker and save the race.")

func update_gate_controls(e) -> void:
	var drawing: bool=e.tool_name=="draw_race"
	gate_controls.visible=drawing and not e.event_guide.active(e)
	if not drawing:return
	var count: int=e.draft_points.size()
	var circuit: bool=e._option_value(mode)=="circuit"
	if circuit:placing_finish=false
	gate_step.text="1. Place START marker on a road" if count==0 else ("3. Click a road to place FINISH" if placing_finish else "2. Place CHECKPOINT %d, or finish the race"%count)
	# Clicks already add checkpoints by default; only expose this button
	# if the user wants to switch back from placing the finish.
	checkpoint_gate_button.visible=placing_finish
	checkpoint_gate_button.disabled=count==0 or count>=(99 if not circuit else 100)
	finish_gate_button.text="Finish circuit at start" if circuit else "Place finish marker"
	finish_gate_button.disabled=count<(3 if circuit else 1) or (not circuit and count>=100)

func begin_checkpoint(e) -> void:
	if e._editing_locked() or not e.source_ready:return
	var identity: String=e.source_id
	var after_gate: int=e.source_anchor
	if e.authoring.race_at_id(identity).is_empty():
		e._notice("Select a saved street race before adding checkpoints.")
		return
	if is_instance_valid(e.event_tabs):e.event_tabs.current_tab=0
	e._choose_tool("race_checkpoint")
	e.source_id=identity
	e.source_anchor=after_gate
	e._refresh_authoring();e.open_event_browser()
	e._notice("Click a road to insert the next checkpoint after the selected gate. Press Esc when finished.")

func shift_checkpoint(e,direction: int) -> void:
	if e._editing_locked() or not e.source_ready:return
	if e.authoring.reorder_race_checkpoint(e.source_id,e.source_anchor,direction):
		e.source_anchor+=direction
		e._refresh_authoring()
	else:e._notice(e.authoring.last_error)

func change_competition(e) -> void:
	if updating:return
	var has_ai: bool=e._option_value(competition)=="ai_race"
	opponents.editable=has_ai
	if has_ai and opponents.value<1:opponents.value=2
	commit_settings(e)

func selected_slot() -> int:
	if grid_slot.item_count==0 or grid_slot.selected<0:return -1
	return int(grid_slot.get_item_metadata(grid_slot.selected))
func begin_grid(e) -> void:
	if e._editing_locked() or not e.source_ready:return
	var id: String=e.source_id
	if e.authoring.race_at_id(id).is_empty():
		e._notice("Select a saved race before editing its starting grid.")
		return
	grid_race_id=id
	if is_instance_valid(e.event_tabs):e.event_tabs.current_tab=0
	e._choose_tool("race_grid")
	e.source_id=id;e.source_anchor=-1
	e._refresh_authoring();e.open_event_browser()
	e._notice("Click to place %s. Drag its existing marker to adjust; Esc returns to Select/Edit."%("PLAYER" if selected_slot()==-1 else "AI %d"%(selected_slot()+1)))
func place_grid_slot(e,at_m: Vector2) -> bool:
	var id: String=grid_race_id if e.tool_name=="race_grid" else e.source_id
	if e.authoring.race_at_id(id).is_empty():return false
	var index:=selected_slot()
	var ok: bool=e.authoring.set_race_grid_slot(id,index,e._snap_point(at_m),slot_rotation.value)
	if ok:
		e.source_id=id;e._refresh_authoring()
		e._notice("Saved %s grid start. Ctrl+Z undoes this placement."%("player" if index==-1 else "AI %d"%(index+1)))
	else:e._notice(e.authoring.last_error)
	return ok
func commit_grid_rotation(e) -> void:
	if updating or e._editing_locked() or not e.source_ready:return
	var race: Dictionary=e.authoring.race_at_id(e.source_id)
	if race.is_empty():return
	var slot: Dictionary=Grid.player_slot(race) if selected_slot()==-1 else race.get("enemy_starts",[])[clampi(selected_slot(),0,maxi(0,race.get("enemy_starts",[]).size()-1))]
	if slot.is_empty():return
	if not e.authoring.set_race_grid_slot(e.source_id,selected_slot(),Grid.point(slot),slot_rotation.value):
		e._notice(e.authoring.last_error)
	e._refresh_authoring()
func _sync_rotation(e) -> void:
	var race: Dictionary=e.authoring.race_at_id(e.source_id)
	if race.is_empty():return
	var index:=selected_slot()
	var slot: Dictionary={}
	if index==-1:slot=Grid.player_slot(race)
	elif index<race.get("enemy_starts",[]).size():slot=race.enemy_starts[index]
	if slot.is_empty():return
	updating=true;slot_rotation.value=float(slot.get("rotation",0));updating=false
	e.gizmos.queue_redraw()
func auto_grid(e) -> void:
	if e._editing_locked() or not e.source_ready:return
	var id: String=e.source_id
	if e.authoring.race_at_id(id).is_empty():
		e._notice("Select a race first.");return
	if e.authoring.reset_race_grid(id,e._option_value(formation)):
		e._refresh_authoring()
		e._notice("Reset race grid to %s. Ctrl+Z undoes it."%e._option_value(formation))
	else:e._notice(e.authoring.last_error)
func _sync_objective_layer(e) -> void:
	var selected: Dictionary=e.authoring.race_at_id(e.source_id)
	if selected.is_empty():return
	var index:=clampi(int(objective_index.value)-1,0,selected.points.size()-1)
	objective_layer.value=float(selected.points[index].get("road_layer",0))

const GateShape=preload("res://scripts/world/race_gate_shape.gd")
const GateCanvas=preload("res://scripts/dev/race_gate_shape_canvas.gd")

func begin_gate_shape(e)->void:
	if e._editing_locked() or not e.source_ready:return
	var race:Dictionary=e.authoring.race_at_id(e.source_id)
	if race.is_empty():return
	var index:=clampi(int(objective_index.value)-1,0,race.points.size()-1)
	e.gate_shape_edit.begin(e,str(race.id),index)

func open_gate_shape(e)->void:
	if e._editing_locked() or not e.source_ready:return
	var race:Dictionary=e.authoring.race_at_id(e.source_id)
	if race.is_empty():return
	var identity:String=str(race.id)
	var index:=clampi(int(objective_index.value)-1,0,race.points.size()-1)
	var d:=AcceptDialog.new();d.title=("Start / finish area" if race.mode=="circuit" else "Start area") if index==0 else ("Finish area" if race.mode=="sprint" and index==race.points.size()-1 else "Checkpoint %d area"%index)
	d.ok_button_text="Apply shape"
	d.min_size=Vector2i.ZERO
	d.process_mode=Node.PROCESS_MODE_ALWAYS
	e.add_child(d)
	var scroll:=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	d.add_child(scroll)
	var body:=VBoxContainer.new()
	body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	var available:Vector2=e.get_viewport().get_visible_rect().size
	var instructions:=Label.new()
	instructions.text="Circle is the legacy default. Rectangle: drag corners. Polygon: click vertices in order; drag a corner to edit, right-click to remove. Arrow = race direction. Zoom the grid to draw small details. Start inside the area. Checkpoints clear when crossing the center line inside the outlined shape in the route direction and on the correct level."
	if index==0 and race.mode=="circuit":instructions.text+=" This area is also the finish gate for each lap."
	instructions.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	body.add_child(instructions)
	var tools:=HFlowContainer.new();body.add_child(tools)
	var board=GateCanvas.new();body.add_child(board)
	board.custom_minimum_size=Vector2(minf(480.0,maxf(280.0,available.x-70.0)),minf(420.0,maxf(240.0,available.y-210.0)))
	board.heading=GateShape.forward_for(race.points,index,race.mode=="circuit")
	board.circle_radius=float(race.get("start_radius",8) if index==0 else race.get("checkpoint_radius",16))
	board.set_vertices(GateShape.vertices(race.points[index]))
	var status:=Label.new();body.add_child(status)
	board.change_callback=func():
		var point:Dictionary=race.points[index].duplicate(true)
		if board.points.is_empty():point.erase("shape")
		else:point.shape=board.encoded()
		var valid:bool=(not board.adding or not board.points.is_empty()) and GateShape.valid(point,float(e.authoring.doc.world.width),float(e.authoring.doc.world.height))
		d.get_ok_button().disabled=not valid
		status.text=("Ready — Ctrl+Z undoes the committed shape." if valid else "Draw a simple polygon around the white center, inside the map and 60 m boundary.")
	e._btn("Circle",tools,func():board.set_vertices(PackedVector2Array()))
	e._btn("Rectangle",tools,board.rectangle)
	e._btn("Draw polygon",tools,board.begin_polygon)
	e._btn("↶ 15°",tools,func():board.transform_vertices(-PI/12,1))
	e._btn("↷ 15°",tools,func():board.transform_vertices(PI/12,1))
	e._btn("Smaller",tools,func():board.transform_vertices(0,.8))
	e._btn("Larger",tools,func():board.transform_vertices(0,1.25))
	e._btn("Grid zoom +",tools,func():board.zoom_grid(.5))
	e._btn("Grid zoom −",tools,func():board.zoom_grid(2.0))
	d.confirmed.connect(func():
		if e._editing_locked() or not e.authoring.set_race_gate_shape(identity,index,board.encoded()):
			e._notice(e.authoring.last_error)
		else:
			e._refresh_authoring()
			e._notice("Updated the gate activation shape. Ctrl+Z undoes it.")
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered_clamped(Vector2i(minf(860.0,available.x*.90),minf(690.0,available.y*.86)),.90)
	board.change_callback.call()

func apply_objective_layer(e) -> void:
	if e._editing_locked():return
	if e.authoring.set_race_objective_layer(e.source_id,int(objective_index.value)-1,int(objective_layer.value)):
		e._refresh_authoring()
		e._notice("Updated race objective elevation.")
	else:e._notice(e.authoring.last_error)

func update(e) -> void:
	if panel==null or not e.source_ready:return
	var selected: Dictionary=e.authoring.race_at_id(e.source_id)
	panel.visible=e.tool_name in ["draw_race","race_grid","race_checkpoint"] or not selected.is_empty()
	update_gate_controls(e)
	edit_button.disabled=selected.is_empty() or e._editing_locked()
	var in_events:bool=is_instance_valid(e.event_race_settings) and e.race_settings.get_parent()==e.event_race_settings
	race_list.visible=not in_events
	edit_button.visible=not selected.is_empty() and e.tool_name!="draw_race" and not in_events
	direct_shape_button.visible=not selected.is_empty() and e.tool_name!="draw_race"
	direct_shape_button.disabled=edit_button.disabled
	objective_index.visible=direct_shape_button.visible
	grid_edit_fields.visible=not selected.is_empty() and e.tool_name!="draw_race"
	route_edit_fields.visible=not selected.is_empty() and e.tool_name!="draw_race"
	updating=true
	var stamp: int=hash(e.authoring.doc.get("races",[]))
	if stamp!=list_stamp:
		list_stamp=stamp;race_list.clear();race_list.add_item("Draw a new race");race_list.set_item_metadata(0,"")
		for race in e.authoring.doc.get("races",[]):
			var level: int=int(race.get("required_player_level",1))
			var suffix: String="  /  LV %d"%level if level>1 else ""
			race_list.add_item(str(race.name)+suffix)
			race_list.set_item_metadata(race_list.item_count-1,str(race.id))
	if not selected.is_empty() and e.tool_name!="draw_race":
		objective_index.max_value=selected.points.size()
		var grade_stamp: String=str(e.source_id)+str(selected.points)+str(int(objective_index.value))
		if grade_stamp!=objective_stamp:
			objective_stamp=grade_stamp
			_sync_objective_layer(e)
		title.text=str(selected.name)
		required_level.set_value_no_signal(float(selected.get("required_player_level",1)))
		mode.select(1 if selected.mode=="circuit" else 0)
		laps.value=float(selected.get("laps",1));radius.value=float(selected.get("checkpoint_radius",16))
		start_radius.value=float(selected.get("start_radius",8));time_limit.value=float(selected.get("time_limit",0))
		var rival_count: int=selected.get("enemy_starts",[]).size()
		competition.select(1 if rival_count==0 else 0)
		opponents.value=float(maxi(1,rival_count))
		for i in formation.item_count:
			if str(formation.get_item_metadata(i))==str(selected.get("formation","single_file")):formation.select(i);break
		for i in race_list.item_count:
			if str(race_list.get_item_metadata(i))==e.source_id:race_list.select(i);break
		var signature: String=str(e.source_id)+":"+str(selected.get("enemy_starts",[]).size())
		if signature!=slots_stamp:
			slots_stamp=signature
			grid_slot.clear();grid_slot.add_item("Player start");grid_slot.set_item_metadata(0,-1)
			for i in selected.get("enemy_starts",[]).size():
				grid_slot.add_item("AI %d start"%(i+1));grid_slot.set_item_metadata(i+1,i)
			grid_slot.select(clampi(grid_slot.selected,0,maxi(0,grid_slot.item_count-1)))
		var slot_index:=selected_slot()
		var slot: Dictionary=Grid.player_slot(selected) if slot_index==-1 else selected.enemy_starts[clampi(slot_index,0,maxi(0,selected.enemy_starts.size()-1))]
		slot_rotation.value=float(slot.get("rotation",0))
	laps.editable=e._option_value(mode)=="circuit"
	laps.visible=laps.editable
	opponents.editable=e._option_value(competition)=="ai_race"
	opponents.visible=opponents.editable
	formation.visible=opponents.editable
	updating=false
func commit_settings(e) -> void:
	if updating or e._setting_controls or not e.source_ready or e._editing_locked():return
	laps.editable=e._option_value(mode)=="circuit"
	if e.tool_name=="draw_race":e._update_context_panels();return
	var race: Dictionary=e.authoring.race_at_id(e.source_id)
	if race.is_empty():return
	var points: Array[Vector2]=[]
	for p in race.points:points.append(Vector2(p.x,p.y))
	if e.authoring.save_race(points,settings(e),e.source_id).is_empty():e._notice(e.authoring.last_error)
	e._refresh_authoring()
func finish(e) -> String:
	var id: String=e.authoring.save_race(e.draft_points,settings(e),editing_id)
	if not id.is_empty():editing_id="";placing_finish=false
	return id


func _form_label(parent: Node, text_value: String) -> Label:
	var label:=Label.new()
	label.text=text_value
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size",12)
	if text_value==text_value.to_upper() and not text_value.is_empty():
		label.add_theme_color_override("font_color",Color("#8ec5ff"))
	parent.add_child(label)
	return label

func _form_column(parent: Node, width: float) -> VBoxContainer:
	var column:=VBoxContainer.new()
	column.custom_minimum_size.x=width
	column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",10)
	var card:=PanelContainer.new()
	card.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var style:=StyleBoxFlat.new()
	style.bg_color=Color("#202936")
	style.border_color=Color("#394b60")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	for side in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]:style.set_content_margin(side,12)
	card.add_theme_stylebox_override("panel",style)
	parent.add_child(card)
	card.add_child(column)
	return column

# A scrollable page isolates column/content minimum sizes from the Window.
# Flow columns wrap on narrower screens instead of widening the dialog.
func _dialog_page(tabs: TabContainer, caption: String) -> HFlowContainer:
	var scroll:=ScrollContainer.new()
	scroll.name=caption
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus=true
	tabs.add_child(scroll)
	var columns:=HFlowContainer.new()
	columns.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("h_separation",10)
	columns.add_theme_constant_override("v_separation",10)
	scroll.add_child(columns)
	return columns

static func dialog_target_size(available: Vector2) -> Vector2i:
	# Reserve space for the parent window border, title and game background.
	return Vector2i(maxi(1,mini(980,floori(available.x*.90))),
		maxi(1,mini(620,floori(available.y*.86))))

func _build_dialog(e) -> void:
	dialog=AcceptDialog.new()
	dialog.name="EditRaceDialog"
	dialog.title="Edit Race"
	dialog.ok_button_text="Cancel"
	dialog.min_size=Vector2i(0,0)
	dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	e.add_child(dialog)
	var body:=VBoxContainer.new()
	body.add_theme_constant_override("separation",12)
	dialog.add_child(body)
	var tabs:=TabContainer.new()
	tabs.name="RaceEditTabs"
	dialog_tabs=tabs
	tabs.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_child(tabs)
	var columns:=_dialog_page(tabs,"Race Setup")
	var basics:=_form_column(columns,280)
	_form_label(basics,"RACE SETTINGS")
	dialog_name=LineEdit.new();dialog_name.max_length=80
	dialog_name.placeholder_text="Race name";basics.add_child(dialog_name)
	_form_label(basics,"Race type")
	dialog_type=OptionButton.new()
	for pair in [["Point to point","point_to_point"],["Circuit","circuit"],["Time trial (solo)","time_trial"]]:
		dialog_type.add_item(pair[0])
		dialog_type.set_item_metadata(dialog_type.item_count-1,pair[1])
	basics.add_child(dialog_type)
	dialog_type.item_selected.connect(func(_index: int)->void:_update_dialog_type())
	dialog_laps=e._number(basics,"Laps (circuit)",1,20,1);dialog_laps.step=1
	_form_label(basics,"Starting grid")
	dialog_formation=e._options(basics,"Formation",Grid.FORMATIONS)
	dialog_radius=e._number(basics,"Default checkpoint circle radius m",4,60,16)
	dialog_start_radius=e._number(basics,"Default start circle radius m",3,30,8)
	dialog_time_limit=e._number(basics,"Time limit sec (0=off)",0,7200,0)
	# Put the actual career level field on the first page, rather than hiding it.
	career_level=e._number(basics,"Driver level (1 = unlocked)",1,100,1);career_level.step=1
	career_level.tooltip_text="Minimum driver level to enter this solo career race."
	var route_note:=_form_label(basics,"Routes and checkpoint positions are edited on the map. Select a gate and use Edit shape on map to draw or adjust a rectangle or custom polygon directly on the road. Circuits need at least three gates.")
	route_note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var awards:=_form_column(columns,200)
	_form_label(awards,"REWARDS ON WIN")
	dialog_cash=e._number(awards,"Cash $",0,1000000,0);dialog_cash.step=1
	dialog_driver_xp=e._number(awards,"Driver XP",0,100000,0);dialog_driver_xp.step=1
	dialog_car_xp=e._number(awards,"Vehicle XP",0,100000,0);dialog_car_xp.step=1
	multiplayer_rewards_button=e._btn("Set Multiplayer Rewards...",awards,_open_multiplayer_rewards)
	multiplayer_rewards_button.tooltip_text="Configure first-place multiplayer cash, driver XP, car XP and upgrade-part drop chance on this race."
	var win_hint:=_form_label(awards,"Paid once per completed run: beat the AI or finish a solo time trial. Losses, false starts and quit runs award nothing.")
	win_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var enemy_page:=_dialog_page(tabs,"AI Opponents")
	var enemies:=_form_column(enemy_page,360)
	_form_label(enemies,"OPPONENT LINEUP")
	dialog_opponents=e._number(enemies,"AI opponents (0–%d)"%Grid.MAX_RIVALS,0,Grid.MAX_RIVALS,2);dialog_opponents.step=1
	dialog_opponents.value_changed.connect(func(_value: float):_update_dialog_type())
	pool_summary=_form_label(enemies,"")
	pool_search=LineEdit.new()
	pool_search.placeholder_text="Search manufacturer, model or type..."
	pool_search.text_changed.connect(func(_value: String)->void:_refresh_pool())
	enemies.add_child(pool_search)
	pool_brand=OptionButton.new()
	pool_brand.fit_to_longest_item=false
	pool_brand.add_item("All manufacturers")
	var brands: Array[String]=[]
	for car in Catalog.all():
		var brand:=str(car.get("brand",""))
		if not brand.is_empty() and not brands.has(brand):brands.append(brand)
	brands.sort()
	for brand in brands:pool_brand.add_item(brand)
	var filters:=HBoxContainer.new()
	enemies.add_child(filters)
	pool_brand.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	filters.add_child(pool_brand)
	pool_class=OptionButton.new()
	filters.add_child(pool_class)
	for grade in ["All classes","E","D","C","B","A","S"]:pool_class.add_item(grade)
	pool_class.item_selected.connect(func(_index:int):_refresh_pool())
	pool_brand.item_selected.connect(func(_index: int):_refresh_pool())
	pool_type=OptionButton.new()
	pool_type.name="OpponentVehicleType"
	pool_type.fit_to_longest_item=false
	pool_type.tooltip_text="Filter AI models by body type or segment. Filters never change selected opponents."
	pool_type.add_item("All vehicle types")
	pool_type.set_item_metadata(0,"")
	var types: Array[String]=[]
	for car in Catalog.all():
		for tag in SelectionMetadata.tags(car):
			if tag not in types:types.append(tag)
	types.sort()
	for tag in types:
		pool_type.add_item(tag)
		pool_type.set_item_metadata(pool_type.item_count-1,tag)
	enemies.add_child(pool_type)
	pool_type.item_selected.connect(func(_index:int):_refresh_pool())
	pool_sort=OptionButton.new()
	for caption in ["Name A–Z","Name Z–A","Power: high to low","Weight: low to high","Price: low to high","Price: high to low"]:pool_sort.add_item(caption)
	enemies.add_child(pool_sort)
	pool_sort.item_selected.connect(func(_index: int):_refresh_pool())
	pool_selected_only=CheckBox.new()
	pool_selected_only.text="Show selected vehicles only"
	enemies.add_child(pool_selected_only)
	pool_selected_only.toggled.connect(func(_enabled: bool):_refresh_pool())
	pool_list=ItemList.new()
	pool_list.select_mode=ItemList.SELECT_TOGGLE
	pool_list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	pool_list.custom_minimum_size.y=240
	enemies.add_child(pool_list)
	pool_list.multi_selected.connect(_pool_selected)
	pool_actions=HBoxContainer.new();enemies.add_child(pool_actions)
	e._btn("Select shown",pool_actions,_select_visible_pool)
	e._btn("Clear pool",pool_actions,_clear_pool)
	_form_label(enemies,"Click vehicles to toggle selection. Filters never clear the pool. Each run draws its AI lineup from the selected models and rolls upgrades for the chosen difficulty.")
	var career:=_dialog_page(tabs,"Career & Unlocks")
	var rules:=_form_column(career,260)
	_form_label(rules,"CAREER PROGRESSION")
	career_category=e._options(rules,"Event category",EventRules.CATEGORIES)
	var difficulty_note:=_form_label(rules,"Difficulty: Easy / Medium / Hard is chosen by the player at race start. Existing reward tiers are preserved.")
	difficulty_note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var level_note:=_form_label(rules,"Required driver level is on the Race Setup tab. Level 1 leaves the race unlocked by driver level.")
	level_note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	career_car_level=e._number(rules,"Minimum car level",1,50,1);career_car_level.step=1
	career_repeatable=CheckBox.new()
	career_repeatable.text="Repeatable after first win"
	career_repeatable.button_pressed=true
	rules.add_child(career_repeatable)
	_form_label(rules,"FIRST WIN BONUS (added to normal rewards)")
	career_first_cash=e._number(rules,"Cash $",0,1000000,0);career_first_cash.step=1
	career_first_driver_xp=e._number(rules,"Driver XP",0,100000,0);career_first_driver_xp.step=1
	career_first_car_xp=e._number(rules,"Vehicle XP",0,100000,0);career_first_car_xp.step=1
	var locks:=_form_column(career,310)
	_form_label(locks,"REQUIRED PREVIOUS RACES (all must be won)")
	career_prerequisites=ItemList.new()
	career_prerequisites.select_mode=ItemList.SELECT_MULTI
	career_prerequisites.custom_minimum_size.y=120
	career_prerequisites.multi_selected.connect(func(index: int,chosen: bool)->void:
		var id: String=str(career_prerequisites.get_item_metadata(index))
		if chosen and not _career_race_ids.has(id):_career_race_ids.append(id)
		elif not chosen:_career_race_ids.erase(id))
	locks.add_child(career_prerequisites)
	_form_label(locks,"ELIGIBLE PLAYER VEHICLES (none = all owned cars)")
	var shortcuts:=HBoxContainer.new()
	locks.add_child(shortcuts)
	entry_class=OptionButton.new()
	shortcuts.add_child(entry_class)
	for grade in ["E","D","C","B","A","S"]:entry_class.add_item(grade)
	e._btn("Add stock class",shortcuts,_add_eligible_class)
	e._btn("Clear",shortcuts,func():
		_career_car_ids.clear()
		career_require_cars.deselect_all())
	career_require_cars=ItemList.new()
	career_require_cars.select_mode=ItemList.SELECT_MULTI
	career_require_cars.custom_minimum_size.y=150
	career_require_cars.multi_selected.connect(func(index: int,chosen: bool)->void:
		var id: String=str(career_require_cars.get_item_metadata(index))
		if chosen and not _career_car_ids.has(id):_career_car_ids.append(id)
		elif not chosen:_career_car_ids.erase(id))
	locks.add_child(career_require_cars)
	var note:=_form_label(locks,"Ctrl-click to select multiple. Prerequisite chains must be acyclic. First-win bonuses are paid only once; repeat rewards apply on every subsequent win.")
	note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var underground_tab:=_dialog_page(tabs,"Underground & Stakes")
	var crime:=_form_column(underground_tab,270)
	_form_label(crime,"ILLEGAL RACE / ESCAPE CHALLENGE")
	career_heat=e._number(crime,"Wanted level (0 = legal)",0,5,0);career_heat.step=1
	career_escape=e._number(crime,"Escape deadline (seconds)",30,300,90);career_escape.step=1
	career_entry_fee=e._number(crime,"Entry fee ($, lost on failure)",0,50000,0);career_entry_fee.step=1
	career_street_rep=e._number(crime,"Underground reputation reward",0,30,0);career_street_rep.step=1
	career_required_rep=e._number(crime,"Required underground reputation",0,100000,0);career_required_rep.step=1
	var crime_hint:=_form_label(crime,"Set wanted level above zero to dispatch police at race start. Winners must clear heat before collecting prizes. Entry fees are paid on staging; legal races remain police-free. Use time trial for a solo escape challenge.")
	crime_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var multiplayer_tab:=_dialog_page(tabs,"Multiplayer Rewards")
	var loot_column:=_form_column(career,235)
	_form_label(loot_column,"PARTS & CLASS")
	loot_ui=LootControls.new()
	loot_column.add_child(loot_ui)
	loot_ui.setup(true,func()->Dictionary:return {"difficulty":legacy_difficulty,"required_player_level":int(career_level.value),"race_heat":int(career_heat.value)})
	career_level.value_changed.connect(loot_ui.refresh)
	career_heat.value_changed.connect(loot_ui.refresh)
	var online_fields:=_form_column(multiplayer_tab,280)
	_form_label(online_fields,"FRIEND RACE REWARDS")
	online_use_custom=CheckBox.new()
	online_use_custom.text="Use custom multiplayer prizes for this race"
	online_fields.add_child(online_use_custom)
	online_cash=e._number(online_fields,"First-place cash $",0,OnlineRewards.MAX_EXACT_REWARD,0)
	online_cash.step=1
	online_driver_xp=e._number(online_fields,"First-place driver XP",0,OnlineRewards.MAX_EXACT_REWARD,0)
	online_driver_xp.step=1
	online_car_xp=e._number(online_fields,"First-place vehicle XP",0,OnlineRewards.MAX_EXACT_REWARD,0)
	online_car_xp.step=1
	online_part_chance=e._number(online_fields,"Part reward · 0 off / 100 on",0,100,100)
	online_part_chance.step=100
	var online_hint:=_form_label(online_fields,"Lower places scale automatically. A 0 reward disables that currency or item chance. Only 2–4 player races that finish and pass the host's checkpoint validation can claim prizes.")
	online_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	for field in [online_cash, online_driver_xp, online_car_xp]:
		field.tooltip_text="No gameplay reward cap. Enter a nonnegative whole number; values must remain exactly representable when saved to the published world."
	var online_right:=_form_column(multiplayer_tab,300)
	_form_label(online_right,"LIVE 1ST–4TH PLACE PREVIEW")
	online_preview=_form_label(online_right,"")
	online_preview.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var online_notice:=_form_label(online_right,"Multiplayer prizes are separate from the solo race rewards and career first-win bonuses. Uncheck custom prizes for game-owned values that scale with the career reward tier and unlock requirements. Save Race Settings, then Save to Game / publish the map. Every online player must run the same published world build.")
	online_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	online_use_custom.toggled.connect(func(_enabled: bool):_update_online_rewards())
	for field in [career_level,career_heat]:
		field.value_changed.connect(func(_value: float):_update_online_rewards())
	for spin in [online_cash,online_driver_xp,online_car_xp,online_part_chance]:
		spin.value_changed.connect(func(_value: float):_update_online_rewards())
	var foot:=HBoxContainer.new();body.add_child(foot)
	dialog_message=_form_label(foot,"")
	dialog_message.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	dialog_save_button=e._btn("Save Race Settings",foot,func():_save_dialog(e))

## Resolve the actual tab by title instead of relying on an index that
## changes when new career tabs are inserted.
func _open_multiplayer_rewards() -> void:
	if not is_instance_valid(dialog_tabs):return
	for index in dialog_tabs.get_tab_count():
		if dialog_tabs.get_tab_title(index)=="Multiplayer Rewards":
			dialog_tabs.current_tab=index
			return

func _update_dialog_type() -> void:
	if not is_instance_valid(pool_actions):return
	var kind:=str(dialog_type.get_selected_metadata())
	var solo:=kind=="time_trial"
	dialog_laps.editable=kind=="circuit"
	dialog_opponents.editable=not solo
	dialog_formation.disabled=solo
	pool_list.mouse_filter=Control.MOUSE_FILTER_IGNORE if solo else Control.MOUSE_FILTER_STOP
	pool_summary.text="Solo time trial — no enemy cars" if solo else ("%d eligible models  /  %d AI per race"%[selected_pool.size(),int(dialog_opponents.value)] if not selected_pool.is_empty() else "%d AI per race — empty pool copies player car"%int(dialog_opponents.value))
	pool_search.editable=not solo
	pool_brand.disabled=solo
	pool_class.disabled=solo
	pool_type.disabled=solo
	pool_sort.disabled=solo
	pool_selected_only.disabled=solo
	for action in pool_actions.get_children():action.disabled=solo
	_update_online_rewards()

func _update_online_rewards() -> void:
	if not is_instance_valid(online_use_custom) or not is_instance_valid(online_preview):
		return
	var custom: bool=online_use_custom.button_pressed
	for field in [online_cash,online_driver_xp,online_car_xp,online_part_chance]:
		field.editable=custom
	var kind: String="circuit" if str(dialog_type.get_selected_metadata())=="circuit" else "street"
	var rules: Dictionary={
		"multiplayer_reward_custom":custom,
		"multiplayer_reward_cash":int(online_cash.value),
		"multiplayer_reward_player_xp":int(online_driver_xp.value),
		"multiplayer_reward_car_xp":int(online_car_xp.value),
		"multiplayer_reward_part_chance":int(online_part_chance.value)}
	if is_instance_valid(career_level) and is_instance_valid(career_heat):
		rules["difficulty"]=legacy_difficulty
		rules["required_player_level"]=int(career_level.value)
		rules["race_heat"]=int(career_heat.value)
	online_preview.text="Custom first-place prizes" if custom else "Career-balanced default prizes ("+Loot.NAMES[Loot.band(rules,kind)]+")"
	for place in range(1,5):
		var payout: Dictionary=OnlineRewards.payouts(kind,place,rules)
		online_preview.text+="\n%d.  %s  /  %d DRIVER XP  /  %d CAR XP  /  %d%% PART" % [
			place,VehicleOwnership.dollars(int(payout.get("cash",0))),
			int(payout.get("player_xp",0)),int(payout.get("car_xp",0)),
			OnlineRewards.part_chance(place,rules)]

func open_selected(e) -> void:
	open_for(e,e.source_id)

func open_for(e,id: String) -> void:
	if not e.source_ready or e._editing_locked():return
	var race: Dictionary=e.authoring.race_at_id(id)
	if race.is_empty():
		e._notice("Place or select a race before opening Edit Race.")
		return
	dialog_race_id=id
	dialog_name.text=str(race.name)
	var rival_count: int=race.get("enemy_starts",[]).size()
	var race_kind: String=str(race.get("race_kind","circuit" if str(race.mode)=="circuit" else ("time_trial" if rival_count==0 else "point_to_point")))
	dialog_type.select(["point_to_point","circuit","time_trial"].find(race_kind))
	dialog_laps.value=float(race.get("laps",1))
	dialog_opponents.value=float(rival_count)
	for i in dialog_formation.item_count:
		if str(dialog_formation.get_item_metadata(i))==str(race.get("formation","single_file")):
			dialog_formation.select(i)
			break
	dialog_radius.value=float(race.get("checkpoint_radius",16))
	dialog_start_radius.value=float(race.get("start_radius",8))
	dialog_time_limit.value=float(race.get("time_limit",0))
	dialog_cash.value=float(race.get("reward_cash",0))
	dialog_driver_xp.value=float(race.get("reward_player_xp",0))
	dialog_car_xp.value=float(race.get("reward_car_xp",0))
	var online_kind: String="circuit" if race.get("mode","")=="circuit" else "street"
	online_use_custom.button_pressed=bool(race.get("multiplayer_reward_custom",false))
	var standard_rules:=race.duplicate(true)
	standard_rules["multiplayer_reward_custom"]=false
	var standard: Dictionary=OnlineRewards.payouts(online_kind,1,standard_rules)
	online_cash.value=float(race.get("multiplayer_reward_cash",standard.get("cash",0)))
	online_driver_xp.value=float(race.get("multiplayer_reward_player_xp",standard.get("player_xp",0)))
	online_car_xp.value=float(race.get("multiplayer_reward_car_xp",standard.get("car_xp",0)))
	online_part_chance.set_value_no_signal(0 if int(race.get("multiplayer_reward_part_chance",100))==0 else 100)
	for i in career_category.item_count:
		if str(career_category.get_item_metadata(i))==str(race.get("category","street")):career_category.select(i)
	legacy_difficulty=str(race.get("difficulty","rookie"))
	career_level.value=float(race.get("required_player_level",1))
	career_car_level.value=float(race.get("required_car_level",1))
	career_repeatable.button_pressed=bool(race.get("repeatable",true))
	career_first_cash.value=float(race.get("first_win_reward_cash",0))
	career_first_driver_xp.value=float(race.get("first_win_reward_player_xp",0))
	career_first_car_xp.value=float(race.get("first_win_reward_car_xp",0))
	career_heat.value=float(race.get("race_heat",0))
	career_escape.value=float(race.get("escape_time_limit",90))
	career_entry_fee.value=float(race.get("entry_fee",0))
	career_street_rep.value=float(race.get("underground_rep_reward",0))
	career_required_rep.value=float(race.get("required_underground_rep",0))
	_career_race_ids.clear()
	for other in race.get("prerequisite_races",[]):_career_race_ids.append(str(other))
	_career_car_ids.clear()
	for car in race.get("required_vehicle_ids",[]):_career_car_ids.append(str(car))
	career_prerequisites.clear()
	for other in e.authoring.doc.get("races",[]):
		if str(other.id)==id:continue
		career_prerequisites.add_item(str(other.name)+"  ("+str(other.id)+")")
		var index:=career_prerequisites.item_count-1
		career_prerequisites.set_item_metadata(index,str(other.id))
		if _career_race_ids.has(str(other.id)):career_prerequisites.select(index,false)
	career_require_cars.clear()
	for car in Catalog.all():
		career_require_cars.add_item(str(car.get("display_name",car.id))+"   ["+_grade(car)+"]")
		var index:=career_require_cars.item_count-1
		career_require_cars.set_item_metadata(index,str(car.id))
		if _career_car_ids.has(str(car.id)):career_require_cars.select(index,false)
	loot_ui.restore(race)
	selected_pool.clear()
	for vehicle_id in race.get("opponent_pool",[]):
		selected_pool.append(str(vehicle_id))
	pool_brand.select(0)
	pool_class.select(0)
	pool_type.select(0)
	pool_sort.select(0)
	pool_selected_only.set_pressed_no_signal(false)
	pool_search.clear()
	dialog_message.text=""
	_refresh_pool()
	_update_dialog_type()
	dialog_tabs.current_tab=0
	dialog.popup_centered_clamped(dialog_target_size(e.get_viewport().get_visible_rect().size),0.90)

func _refresh_pool() -> void:
	if not is_instance_valid(pool_list) or not is_instance_valid(pool_sort):return
	pool_syncing=true
	pool_list.clear()
	var query:=SelectionMetadata.normalized(pool_search.text)
	var vehicle_type:=str(pool_type.get_selected_metadata())
	var vehicles:=Catalog.all().duplicate()
	vehicles.sort_custom(_pool_less)
	for vehicle in vehicles:
		var id:=str(vehicle.get("id",""))
		if pool_brand.selected>0 and str(vehicle.get("brand",""))!=pool_brand.get_item_text(pool_brand.selected):continue
		if pool_selected_only.button_pressed and not selected_pool.has(id):continue
		var tags:=SelectionMetadata.tags(vehicle)
		if not vehicle_type.is_empty() and vehicle_type not in tags:continue
		var label_text:=str(vehicle.get("display_name",id))
		if not query.is_empty() and query not in SelectionMetadata.normalized(label_text+" "+id+" "+" ".join(tags)):
			continue
		var grade:=_grade(vehicle)
		if pool_class.selected>0 and grade!=pool_class.get_item_text(pool_class.selected):continue
		if pool_class.selected>0:label_text+="   ["+grade+"]"
		if not tags.is_empty():label_text+="   ("+", ".join(tags)+")"
		pool_list.add_item(label_text)
		var index:=pool_list.item_count-1
		pool_list.set_item_metadata(index,id)
		if selected_pool.has(id):pool_list.select(index,false)
	pool_syncing=false
	_update_dialog_type()

func _pool_less(a: Dictionary,b: Dictionary) -> bool:
	var an:=str(a.get("display_name",a.id)).to_lower()
	var bn:=str(b.get("display_name",b.id)).to_lower()
	var key: String=""
	match pool_sort.selected:
		1:return an>bn
		2:key="power_kw"
		3:key="mass_kg"
		4,5:key="price_usd"
	if not key.is_empty():
		var av:=float(a.get(key,0))
		var bv:=float(b.get(key,0))
		if av!=bv:return av>bv if pool_sort.selected in [2,5] else av<bv
	return an<bn

func _pool_selected(index: int,is_selected: bool) -> void:
	if pool_syncing or str(dialog_type.get_selected_metadata())=="time_trial":return
	var id:=str(pool_list.get_item_metadata(index))
	if is_selected and not selected_pool.has(id):selected_pool.append(id)
	elif not is_selected:selected_pool.erase(id)
	if pool_selected_only.button_pressed:_refresh_pool.call_deferred()
	_update_dialog_type()

func _select_visible_pool() -> void:
	if str(dialog_type.get_selected_metadata())=="time_trial":return
	for i in pool_list.item_count:
		var id:=str(pool_list.get_item_metadata(i))
		if not selected_pool.has(id):selected_pool.append(id)
	_refresh_pool()

func _clear_pool() -> void:
	if str(dialog_type.get_selected_metadata())=="time_trial":return
	selected_pool.clear()
	_refresh_pool()

func _save_dialog(e) -> void:
	if e._editing_locked() or not e.source_ready:return
	var race: Dictionary=e.authoring.race_at_id(dialog_race_id)
	if race.is_empty():
		dialog_message.text="Race no longer exists. Select another race."
		return
	if _career_car_ids.size()>128:
		dialog_message.text="Select at most 128 eligible models. Clear the list to allow every car."
		return
	var kind:=str(dialog_type.get_selected_metadata())
	if kind=="circuit" and race.points.size()<3:
		dialog_message.text="Add a checkpoint on the road before switching to Circuit."
		return
	var options: Dictionary={
		"name":dialog_name.text.strip_edges(),
		"mode":"circuit" if kind=="circuit" else "sprint",
		"race_kind":kind,
		"laps":int(dialog_laps.value) if kind=="circuit" else 1,
		"checkpoint_radius":dialog_radius.value,
		"start_radius":dialog_start_radius.value,
		"time_limit":dialog_time_limit.value,
		"opponent_count":0 if kind=="time_trial" else int(dialog_opponents.value),
		"formation":str(dialog_formation.get_selected_metadata()),
		"opponent_pool":selected_pool.duplicate(),
		"reward_cash":int(dialog_cash.value),
		"reward_player_xp":int(dialog_driver_xp.value),
		"reward_car_xp":int(dialog_car_xp.value),
		"multiplayer_reward_custom":online_use_custom.button_pressed,
		"multiplayer_reward_cash":int(online_cash.value),
		"multiplayer_reward_player_xp":int(online_driver_xp.value),
		"multiplayer_reward_car_xp":int(online_car_xp.value),
		"multiplayer_reward_part_chance":int(online_part_chance.value),
		"category":str(career_category.get_selected_metadata()),
		"difficulty":legacy_difficulty,
		"required_player_level":int(career_level.value),
		"required_car_level":int(career_car_level.value),
		"repeatable":career_repeatable.button_pressed,
		"first_win_reward_cash":int(career_first_cash.value),
		"first_win_reward_player_xp":int(career_first_driver_xp.value),
		"first_win_reward_car_xp":int(career_first_car_xp.value),
		"prerequisite_races":_career_race_ids.duplicate(),
		"required_vehicle_ids":_career_car_ids.duplicate(),
		"race_heat":int(career_heat.value),
		"escape_time_limit":int(career_escape.value),
		"entry_fee":int(career_entry_fee.value),
		"underground_rep_reward":int(career_street_rep.value) if career_heat.value>0 else 0,
		"required_underground_rep":int(career_required_rep.value)}
	loot_ui.write(options)
	options["_update_loot"]=true
	var points: Array[Vector2]=[]
	for p in race.points:points.append(Vector2(float(p.x),float(p.y)))
	if e.authoring.save_race(points,options,dialog_race_id).is_empty():
		dialog_message.text="Cannot save: "+e.authoring.last_error
		return
	e.source_id=dialog_race_id
	e.source_anchor=-1
	e._refresh_authoring()
	dialog.hide()
	e._notice("Race settings saved. Undo restores the previous setup; Save to Game applies it.")
