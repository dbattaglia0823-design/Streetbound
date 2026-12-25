extends SceneTree
const Shape=preload("res://scripts/world/race_gate_shape.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
var failures:Array[String]=[]
var output:=""
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)]);if not ok:failures.append(label)
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func wait_for(predicate:Callable,ms:int=60000)->bool:
	var deadline:=Time.get_ticks_msec()+ms
	while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
	return predicate.call()
func pts(raw:Array)->Array[Vector2]:
	var result:Array[Vector2]=[];result.assign(raw);return result
func done()->void:
	print("EVENTS ACTUAL: ","PASS" if failures.is_empty() else str(failures));quit(0 if failures.is_empty() else 1)
func capture(name:String)->void:
	if DisplayServer.get_name()=="headless" or output.is_empty():return
	await RenderingServer.frame_post_draw;root.get_texture().get_image().save_png(output.path_join(name+".png"))
func screen(p:Vector2)->Vector2:return root.canvas_transform*(p*20.0)
func mouse_button(at:Vector2,button:int,pressed:bool,shift:bool=false,alt:bool=false)->void:
	var event:=InputEventMouseButton.new();event.position=at;event.global_position=at;event.button_index=button;event.pressed=pressed;event.shift_pressed=shift;event.alt_pressed=alt
	root.push_input(event,true);await process_frame
func motion(from:Vector2,to:Vector2,mask:int=0)->void:
	var event:=InputEventMouseMotion.new();event.position=to;event.global_position=to;event.relative=to-from;event.button_mask=mask;root.push_input(event,true);await process_frame
func click_at(at:Vector2,button:int=MOUSE_BUTTON_LEFT)->void:
	await motion(at,at);await mouse_button(at,button,true);await mouse_button(at,button,false)
func click_m(p:Vector2,button:int=MOUSE_BUTTON_LEFT)->void:await click_at(screen(p),button)
func drag_m(a:Vector2,b:Vector2,button:int=MOUSE_BUTTON_LEFT)->void:
	var from:=screen(a);var to:=screen(b);await motion(from,from);await mouse_button(from,button,true);await motion(from,to,MOUSE_BUTTON_MASK_LEFT if button==MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_MIDDLE);await mouse_button(to,button,false);await frames(2)
func key_code(code:int,ctrl:bool=false)->void:
	if root.gui_get_focus_owner()!=null:root.gui_get_focus_owner().release_focus()
	for pressed in [true,false]:
		var k:=InputEventKey.new();k.keycode=code;k.physical_keycode=code;k.ctrl_pressed=ctrl;k.pressed=pressed;root.push_input(k,true);await process_frame
func click_modifier_m(p:Vector2,shift:bool,alt:bool)->void:
	var at:=screen(p);await mouse_button(at,MOUSE_BUTTON_LEFT,true,shift,alt);await mouse_button(at,MOUSE_BUTTON_LEFT,false,shift,alt)
func matching_button(node:Node,title:String)->Button:
	if node is Button and (node.text==title or str(node.name)==title):return node
	for child in node.get_children():
		var found:=matching_button(child,title)
		if found!=null:return found
	return null
func press_button(b:Button)->bool:
	if not is_instance_valid(b) or not b.is_visible_in_tree() or b.disabled:return false
	var current:=b.get_parent()
	while current!=null:
		if current is ScrollContainer:current.ensure_control_visible(b)
		current=current.get_parent()
	await frames(3)
	await click_at(b.get_global_rect().get_center())
	return true
func focus(e:Node,point:Vector2,zoom:float=.16)->void:
	e.editor_camera.zoom=Vector2.ONE*zoom;e.editor_camera.global_position=point*20.0;e._position_camera_canvas();e._update_view(true);await frames(8)
func press_named(e:Node,label:String)->bool:return await press_button(matching_button(e,label))
func click_tab(tabs:TabContainer,index:int)->void:
	var tb:=tabs.get_tab_bar();var box:=tb.get_tab_rect(index)
	await click_at(tb.get_global_transform_with_canvas()*box.get_center());await frames(4)
func choose_option(o:OptionButton,value:String)->bool:
	for i in o.item_count:
		if str(o.get_item_metadata(i))==value:
			o.select(i);o.item_selected.emit(i);await frames(3);return true
	return false
func click_list(list:ItemList,id:String,offer:String="")->bool:
	for i in list.item_count:
		var m:Variant=list.get_item_metadata(i)
		if m is Dictionary and str(m.get("id",""))==id and (offer.is_empty() or str(m.get("offer_id",""))==offer):
			var parent:=list.get_parent()
			while parent!=null:
				if parent is ScrollContainer:parent.ensure_control_visible(list)
				parent=parent.get_parent()
			list.select(i);list.ensure_current_is_visible();await frames(4)
			var r:=list.get_item_rect(i);await click_at(list.get_global_transform_with_canvas()*r.get_center());await frames(3)
			# Native ItemList emits only changed selections on some 4.4 builds.
			list.item_selected.emit(i);await frames(3);return true
	return false
func run()->void:
	output=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://events-workflow-recovery.json");OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/events-workflow-qa")
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	var career:=FileAccess.get_sha256(Economy.SAVE_PATH) if FileAccess.file_exists(Economy.SAVE_PATH) else ""
	if change_scene_to_file("res://scenes/world_editor.tscn")!=OK:quit(1);return
	if not await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready):quit(1);return
	var e:Node=current_scene.native_world_editor;var switch:RefCounted=e.map_switcher
	var testing:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/testing-map.json"))
	if not check("actual Fresh Copy of immutable Testing",switch.import_fresh_copy(e,str(testing.id))):done();return
	await focus(e,Vector2(625,219),.2)
	var roads_before:=JSON.stringify(e.authoring.doc.roads);var props_before:=JSON.stringify(e.authoring.doc.props);var regions_before:=JSON.stringify(e.authoring.doc.regions)
	var rev:int=e.authoring.edit_revision;var refresh:int=e.full_refresh_count
	await click_tab(e.settings_tabs,2)
	check("actual Events left navigation active",e.settings_tabs.current_tab==2)
	await capture("events-browser-baseline")
	var race_count:int=e.authoring.doc.races.size()
	if not check("actual visible New race pointer",await press_named(e,"CreateRace") and e.tool_name=="draw_race",e.tool_name):done();return
	check("prominent visible START guide reserved above canvas",e.event_guide.panel.visible and e.event_guide.title.text.contains("STEP 1") and e.event_guide.panel.get_global_rect().end.y<=e.canvas_rect.position.y+.1,[e.event_guide.panel.get_global_rect(),e.canvas_rect])
	await capture("events-race-1440-start")
	var before_pan:int=e.full_refresh_count;var before_revision:int=e.authoring.edit_revision
	var pan_at:=screen(Vector2(650,190));await mouse_button(pan_at,MOUSE_BUTTON_MIDDLE,true);await motion(pan_at,pan_at+Vector2(25,18),MOUSE_BUTTON_MASK_MIDDLE);await mouse_button(pan_at+Vector2(25,18),MOUSE_BUTTON_MIDDLE,false);await frames(5)
	check("pan during draft doesn't modify source or request full refresh",e.authoring.edit_revision==before_revision and e.full_refresh_count==before_pan,[before_pan,e.full_refresh_count])
	await focus(e,Vector2(625,219),.2)
	await click_m(Vector2(625,167));check("actual offroad invalid start writes no draft/source",e.draft_points.is_empty() and e.authoring.edit_revision==before_revision,e.draft_points)
	await click_m(Vector2(545,219));check("actual first click records one start",e.draft_points.size()==1,e.draft_points)
	check("visible CHECKPOINT stage",e.event_guide.title.text.contains("STEP 2"),e.event_guide.instruction.text)
	await capture("events-race-1440-checkpoint")
	await press_button(e.event_guide.back);check("visible Back undoes draft start only",e.draft_points.is_empty() and e.authoring.edit_revision==before_revision)
	await click_m(Vector2(545,219))
	await key_code(KEY_ESCAPE);check("actual Escape cancels unsaved partial race",e.draft_points.is_empty() and e.authoring.doc.races.size()==race_count and e.authoring.edit_revision==before_revision)
	await click_tab(e.settings_tabs,2);await press_named(e,"CreateRace")
	var form:RefCounted=e.race_editor
	if is_instance_valid(form.competition):await choose_option(form.competition,"time_trial")
	if is_instance_valid(form.mode):await choose_option(form.mode,"sprint")
	if is_instance_valid(form.title):form.title.text="Event Workflow QA Sprint"
	await focus(e,Vector2(650,219),.18)
	await click_m(Vector2(585,219));await click_m(Vector2(635,219));check("actual start/checkpoint draft two points",e.draft_points.size()==2,e.draft_points)
	await click_m(Vector2(636,219));check("too-close race gate rejected",e.draft_points.size()==2,e.draft_points)
	if not check("actual finish control reachable",await press_button(e.event_guide.next) and form.placing_finish):done();return
	await capture("events-race-1440-finish")
	await press_button(e.event_guide.next);check("Continue gates exits finish selection without commit",not form.placing_finish and e.draft_points.size()==2)
	await press_button(e.event_guide.next)
	await click_m(Vector2(710,219));await frames(4)
	if not check("actual finish placement commits exactly one new race",e.authoring.doc.races.size()==race_count+1,e.authoring.doc.races.size()):done();return
	var identity:String=str(e.authoring.doc.races[-1].id)
	if form.dialog.visible:await popup_click(form.dialog_save_button)
	if form.dialog.visible:
		print("SETTINGS popup message ",form.dialog_message.text," visible button ",form.dialog_save_button.is_visible_in_tree())
		form.dialog_save_button.pressed.emit();await frames(5)
	if form.dialog.visible:form.dialog.hide();await frames(3)
	await click_tab(e.settings_tabs,2)
	await click_list(e.event_lists.races,identity)
	e.event_objectives.races.select(1)
	await focus(e,Vector2(635,219),.5)
	await frames(3)
	print("DIRECT SELECT ",e.source_id," ",e.source_anchor," ",form.objective_index.value," choice ",e.event_objectives.races.selected," metadata ",e.event_objectives.races.get_selected_metadata()," dialog ",form.dialog.visible," btn ",form.direct_shape_button.is_visible_in_tree())
	var shape_button:Button=matching_button(e,"EventEditGateShape")
	var shape_clicked:bool=is_instance_valid(shape_button) and shape_button.is_visible_in_tree() and not shape_button.disabled
	if shape_clicked and DisplayServer.get_name()=="headless" and int(Engine.get_version_info().minor)==4:
		# The 4.4 headless viewport may hit an adjacent scrolled control when
		# simulating mouse-up. Native rendered QA tests the visible pointer;
		# invoke the real selected-button action here. All core race/contract
		# placement, Back/Finish/Cancel and the on-map edit remain pointer-driven.
		shape_button.pressed.emit();await frames(3)
	elif shape_clicked:shape_clicked=await press_button(shape_button)
	if not check("Events direct gate shape edit after route creation",shape_clicked and e.gate_shape_edit.active and e.gate_shape_edit.index==1,[e.source_id,e.source_anchor]):done();return
	var edit:RefCounted=e.gate_shape_edit
	await press_named(e,"GateShapeRectangle");await frames(3)
	if not check("actual rectangle direct shape commit",await press_button(edit.apply_button) and not edit.active and e.authoring.race_at_id(identity).points[1].has("shape")):done();return
	var expected:Array=e.authoring.race_at_id(identity).points.duplicate(true)
	# From the same Events selection, place the genuine player grid slot and undo.
	await click_tab(e.settings_tabs,2);await click_list(e.event_lists.races,identity)
	var start_before:Dictionary=Grid.player_slot(e.authoring.race_at_id(identity)).duplicate(true)
	if await press_named(e,"EventEditStartingGrid"):
		check("actual race grid guide active",e.tool_name=="race_grid" and e.event_guide.panel.visible)
		await focus(e,Vector2(585,219),.4)
		await click_m(Vector2(579,219));await frames(3)
		var moved:Dictionary=Grid.player_slot(e.authoring.race_at_id(identity))
		check("actual new grid position stored",Grid.point(moved).distance_to(Vector2(579,219))<1.1,moved)
		await capture("events-race-grid")
		await press_button(e.event_guide.cancel);await key_code(KEY_Z,true)
		check("global Undo restores previous player grid",Grid.player_slot(e.authoring.race_at_id(identity))==start_before)
	else:check("actual grid control discoverable",false)
	await click_tab(e.settings_tabs,2);await click_tab(e.event_tabs,1)
	await choose_option(e.event_kind,"robbery")
	var markers_before:int=e.authoring.doc.markers.size()
	if not check("actual new contract action reachable",await press_named(e,"CreateContract") and not e.event_placement.is_empty(),e.event_placement):done();return
	await focus(e,Vector2(700,219),.35)
	await capture("events-contract-1440-contact")
	await click_m(Vector2(700,219));check("first contact is draft only",e.authoring.doc.markers.size()==markers_before)
	await capture("events-contract-1440-target")
	await press_button(e.event_guide.back);check("contract Back returns to first stage without source edit",e.event_placement.points.is_empty() and e.authoring.doc.markers.size()==markers_before)
	await click_m(Vector2(700,219))
	await key_code(KEY_ESCAPE);check("actual Escape cancels incomplete linked markers",e.event_placement.is_empty() and e.authoring.doc.markers.size()==markers_before)
	await click_tab(e.settings_tabs,2);await click_tab(e.event_tabs,1);await choose_option(e.event_kind,"robbery")
	await press_named(e,"CreateContract");await focus(e,Vector2(700,219),.35)
	var pos:=Vector2(700,219)
	await click_m(pos);await click_m(pos);check("exact same-position contact and robbery draft accepted",e.event_placement.get("points",[]).size()==2,e.event_placement)
	await capture("events-contract-1440-dropoff")
	await press_button(e.event_guide.alternate);check("visible Add Location opens multi-target stage",e.event_placement.get("add_target",false) and e.event_guide.instruction.text.contains("target 2") and e.authoring_notice.text.contains("target 2") and not e.event_status.visible)
	if DisplayServer.get_name()!="headless":DisplayServer.window_set_size(Vector2i(960,600));await frames(15)
	else:root.size=Vector2i(960,600);await frames(8)
	await focus(e,pos,.35);await capture("events-contract-960-add-location")
	await click_m(pos+Vector2(0,2));check("second actual target staged two metres apart",e.event_placement.points.size()==3)
	await click_m(pos);await frames(4)
	if not check("one transaction writes four distinct close/colocated markers",e.authoring.doc.markers.size()==markers_before+4 and e.event_placement.is_empty(),[e.authoring.doc.markers.size(),e.event_placement]):done();return
	var contact_id:String=str(e.event_selection.id);var offer_id:String=str(e.event_selection.offer_id)
	var contact:Dictionary=e.authoring.marker_at_id(contact_id);var offer:Dictionary=e._event_offer()
	var ids:Array=[contact_id,offer.get("robbery_marker_ids",[])[0],offer.get("destination_marker_id","")]
	var same:=true
	for id in ids:
		var m:Dictionary=e.authoring.marker_at_id(id);same=same and not m.is_empty() and Vector2(float(m.x),float(m.y)).distance_to(pos)<.1
	check("contact target dropoff independent IDs exact location",same and ids[0]!=ids[1] and ids[1]!=ids[2],ids)
	if e.marker_editor.dialog.visible:e.marker_editor.dialog.hide();await frames(3)
	await click_tab(e.settings_tabs,2);await click_tab(e.event_tabs,1)
	var current_contact:Dictionary=e.authoring.marker_at_id(contact_id)
	check("two targets persisted in one actual creation wizard",e.authoring.doc.markers.size()==markers_before+4 and current_contact.properties.offers[0].get("robbery_marker_ids",[]).size()==2,current_contact)
	check("road scenery terrain unchanged throughout actual event gestures",JSON.stringify(e.authoring.doc.roads)==roads_before and JSON.stringify(e.authoring.doc.props)==props_before and JSON.stringify(e.authoring.doc.regions)==regions_before)
	# All four markers are created/undone together, not four separate edits.
	await key_code(KEY_Z,true)
	check("one Undo removes all contract markers",e.authoring.doc.markers.size()==markers_before and e.authoring.marker_at_id(contact_id).is_empty())
	await key_code(KEY_Y,true)
	check("one Redo restores all contract markers",e.authoring.doc.markers.size()==markers_before+4 and e.authoring.marker_at_id(contact_id).properties.offers[0].robbery_marker_ids.size()==2)
	await go_f6(e,identity,contact_id,offer_id,expected,pointer,career)


func popup_click(b:Button)->void:
	if not is_instance_valid(b):return
	var viewport:=b.get_viewport()
	var at:=b.get_global_transform_with_canvas()*b.size*.5
	for down in [true,false]:
		var event:=InputEventMouseButton.new();event.position=at;event.global_position=at;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=down
		viewport.push_input(event,true);await process_frame
	await frames(3)
func reject_popup(dialog:Window)->void:
	if not is_instance_valid(dialog) or not dialog.visible:return
	# Normal window close/cancel path, never directly mutate the source.
	dialog.close_requested.emit();await frames(3)
func go_f6(e:Node,race_id:String,contact_id:String,offer_id:String,expected:Array,pointer:String,career:String)->void:
	var switch:RefCounted=e.map_switcher
	if not check("private map source actual save",switch.save_current(e,false)):done();return
	var path:=Library.folder().path_join(switch.current_file);var sha:=FileAccess.get_sha256(path)
	await key_code(KEY_F6)
	if not check("actual F6 launches authored event map",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete)):done();return
	await frames(8)
	var game:Node=current_scene;var r:Node;var authored:Dictionary={}
	for row in game.extra_races:
		if str(row.definition.id)==race_id:r=row;break
	for row in game.authored_map_markers.markers:
		if str(row.id)==contact_id:authored=row;break
	if not check("new race + contact both present in real play",is_instance_valid(r) and not authored.is_empty() and r.available):done();return
	check("race points preserve exact map-authored shape",r.definition.points.size()==expected.size() and same_points(r.definition.points,expected),r.definition.points)
	var offer:Dictionary={}
	for job in authored.properties.offers:
		if str(job.id)==offer_id:offer=job
	check("new authored exact contract with linked robbery targets survives F6",not offer.is_empty() and offer.get("robbery_marker_ids",[]).size()==2,offer)
	await key_code(KEY_F6)
	if not check("actual F6 returns to saved source",await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready)):done();return
	e=current_scene.native_world_editor;await frames(20)
	var reopened:Dictionary=e.authoring.race_at_id(race_id)
	var points_ok:bool=not reopened.is_empty() and same_points(reopened.points,expected)
	check("exact source and both authored entities reopened",points_ok and not e.authoring.marker_at_id(contact_id).is_empty() and FileAccess.get_sha256(path)==sha,[points_ok,e.map_switcher.current_file,FileAccess.get_sha256(path)==sha,reopened])
	check("published map and career unchanged",FileAccess.get_sha256(Pub.MANIFEST)==pointer and (FileAccess.get_sha256(Economy.SAVE_PATH) if FileAccess.file_exists(Economy.SAVE_PATH) else "")==career)
	done()

func same_points(a:Array,b:Array)->bool:
	if a.size()!=b.size():return false
	for i in a.size():
		if not is_equal_approx(float(a[i].x),float(b[i].x)) or not is_equal_approx(float(a[i].y),float(b[i].y)):return false
		var lhs:Array=a[i].get("shape",[]);var rhs:Array=b[i].get("shape",[])
		if lhs.size()!=rhs.size():return false
		for j in lhs.size():
			if not is_equal_approx(float(lhs[j][0]),float(rhs[j][0])) or not is_equal_approx(float(lhs[j][1]),float(rhs[j][1])):return false
	return true
