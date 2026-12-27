extends SceneTree
const Pub=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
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
	print("TOOLBAR ACTUAL: ","PASS" if failures.is_empty() else str(failures));quit(0 if failures.is_empty() else 1)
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
			list.ensure_current_is_visible();var r:=list.get_item_rect(i);await click_at(list.get_global_transform_with_canvas()*r.get_center());await frames(3);return true
	return false
func resize_window(size:Vector2i)->void:
	if DisplayServer.get_name()!="headless":DisplayServer.window_set_size(size)
	else:root.size=size
	await frames(20)
func popup_choose(menu:Button,wanted:String)->bool:
	if not is_instance_valid(menu) or not menu.is_visible_in_tree():return false
	await press_button(menu);await frames(5)
	var popup:PopupMenu=menu.get_popup()
	if not popup.visible:
		print("MENU NOT OPEN ",menu.name,menu.get_global_rect());return false
	for i in popup.item_count:
		if popup.get_item_text(i)==wanted:
			if popup.is_item_disabled(i):print("MENU ITEM DISABLED ",wanted);popup.hide();return false
			# Actual opened native MenuButton, then keyboard focus and Enter.
			print("POPUP POS ",popup.position," size ",popup.size," viewport ",root.size," menu ",menu.get_global_rect()," embedded ",popup.is_embedded()," current ",popup.get_focused_item())
			await capture("actual-open-"+str(menu.name))
			popup.set_focused_item(i);await process_frame
			for down in [true,false]:
				var evt:=InputEventKey.new();evt.keycode=KEY_ENTER;evt.physical_keycode=KEY_ENTER;evt.pressed=down
				root.push_input(evt,true);await process_frame
			await frames(4)
			print("MENU ACTUAL ",menu.name," ",wanted," index ",i," closed ",not popup.visible)
			return not popup.visible
	popup.hide();return false
func find_menu(e:Node,title:String)->MenuButton:
	var b:=matching_button(e,title)
	return b as MenuButton
func menu_names(menu:MenuButton)->Array:
	var list:Array=[]
	if menu==null:return list
	for i in menu.get_popup().item_count:list.append(menu.get_popup().get_item_text(i))
	return list
func top_geometry(e:Node,label:String)->bool:
	var header:Control=e.root_ui.find_child("BuilderHeader",true,false)
	var tools:Control=e.root_ui.find_child("BuilderTools",true,false)
	var canvas_bar:Rect2=e.canvas_bar.get_global_rect()
	var bounds:Rect2=e.root_ui.get_global_rect()
	var good:bool=header.get_global_rect().end.y<=tools.get_global_rect().position.y+.1 and canvas_bar.end.y<=tools.get_global_rect().position.y+.1 and not header.get_global_rect().intersects(canvas_bar) and tools.get_global_rect().end.y<=e.canvas_rect.position.y+.1
	print(label," header ",header.get_global_rect()," tools ",tools.get_global_rect()," canvas bar ",canvas_bar," canvas ",e.canvas_rect," bound ",bounds)
	for container:Control in [header,tools,e.canvas_bar]:
		for node in container.find_children("*","Button",true,false):
			if node.is_visible_in_tree() and node.get_viewport()==root:
				good=good and container.get_global_rect().grow(.5).encloses(node.get_global_rect())
	return check(label+" bars and visible controls never overlap editable canvas",good)
func run()->void:
	output=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://toolbar-qa-recovery.json");OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/toolbar-qa")
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	var career:=FileAccess.get_sha256(Economy.SAVE_PATH) if FileAccess.file_exists(Economy.SAVE_PATH) else ""
	if change_scene_to_file("res://scenes/world_editor.tscn")!=OK:quit(1);return
	if not await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready):quit(1);return
	var e:Node=current_scene.native_world_editor;var switch:RefCounted=e.map_switcher
	var testing:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/testing-map.json"))
	if not check("actual Fresh Copy immutable Testing",switch.import_fresh_copy(e,str(testing.id))):done();return
	await focus(e,Vector2(625,219),.2)
	await frames(10);await capture("toolbar-1440")
	print("DESKTOP logical viewport ",root.size," canvas ",e.canvas_rect," toolbar ",e.canvas_bar.get_global_rect()," actual display ",DisplayServer.window_get_size())
	await resize_window(Vector2i(960,600));await focus(e,Vector2(625,219),.2);await capture("toolbar-960")
	print("COMPACT logical viewport ",root.size," canvas ",e.canvas_rect," toolbar ",e.canvas_bar.get_global_rect()," actual display ",DisplayServer.window_get_size())
	await verify_candidate(e,pointer,career,testing)

func verify_candidate(e:Node,pointer:String,career:String,testing:Dictionary)->void:
	await resize_window(Vector2i(1440,900));await focus(e,Vector2(625,219),.2)
	await frames(8)
	check("desktop layout leaves map unobstructed",top_geometry(e,"desktop"))
	var merged:Control=e.root_ui.get_node("BuilderHeader")
	check("map selector and undo redo share compact panel",merged.is_ancestor_of(e.map_switcher.selector) and merged.is_ancestor_of(e.canvas_undo) and merged.is_ancestor_of(e.canvas_redo) and merged.size.x<900.0 and e.canvas_bar.size.x<300.0,[merged.size,e.canvas_bar.size])
	var before_doc:String=e.authoring._fingerprint(e.authoring.doc);var before_rev:int=e.authoring.edit_revision
	var file:String=e.map_switcher.current_file
	var saved_path:=Library.folder().path_join(file);var sha:=FileAccess.get_sha256(saved_path)
	var selection:=find_menu(e,"SelectionToolsMenu");var drawing:=find_menu(e,"DrawToolsMenu");var editing:=find_menu(e,"EditActionsMenu");var build:=find_menu(e,"BuildToolsMenu");var map:=find_menu(e,"MapActionsMenu")
	for m in [selection,drawing,editing,build,map]:check("actual grouped menu visible "+str(m.name),m.is_visible_in_tree(),menu_names(m))
	check("all former advanced actions reachable by named menus",menu_names(selection).size()==2 and menu_names(drawing).size()==6 and menu_names(editing).size()==9 and menu_names(build).size()==8 and menu_names(map).size()==5)
	check("reload retains disabled state before rebuild",map.get_popup().is_item_disabled(map.get_popup().get_item_index(2)))
	await press_button(selection);await frames(3)
	check("menu can open without changing the map",selection.get_popup().visible and e.authoring._fingerprint(e.authoring.doc)==before_doc)
	for down in [true,false]:
		var escape:=InputEventKey.new();escape.keycode=KEY_ESCAPE;escape.physical_keycode=KEY_ESCAPE;escape.pressed=down;root.push_input(escape,true);await process_frame
	check("Escape dismisses menu without closing editor",not selection.get_popup().visible and e.active)
	if not e.active:done();return
	if not check("actual Selection popup and Enter box",await popup_choose(selection,"Box select") and e.tool_name=="select_box",e.tool_name):done();return
	check("actual Selection popup road points",await popup_choose(selection,"Road / path points") and e.tool_name=="anchor" and selection.get_popup().is_item_checked(selection.get_popup().get_item_index(1)),e.tool_name)
	for pair in [["Parking lot","draw_terrain"],["Sidewalk","draw_sidewalk"],["Guardrail","draw_guardrail"],["Circular road","place_circle_road"],["Stunt ramp","place:stunt_ramp"]]:
		check("actual Draw popup "+pair[0],await popup_choose(drawing,pair[0]) and e.tool_name==pair[1],e.tool_name)
	check("build menu Measure changes active tool",await popup_choose(build,"Measure points") and e.tool_name=="measure",e.tool_name)
	await key_code(KEY_ESCAPE);await key_code(KEY_V)
	check("Edit menu History opens real modal",await popup_choose(editing,"History") and is_instance_valid(e.history_dialog) and e.history_dialog.visible)
	if is_instance_valid(e.history_dialog):e.history_dialog.hide();await frames(3)
	check("Map menu New Map opens real modal",await popup_choose(map,"New map…") and e.map_switcher.dialog.visible)
	if e.map_switcher.dialog.visible:e.map_switcher.dialog.hide();await frames(3)
	check("Map menu Fresh bundled copy opens real modal",await popup_choose(map,"Fresh bundled copy…") and is_instance_valid(e.map_switcher.fresh_copy_dialog) and e.map_switcher.fresh_copy_dialog.visible)
	if is_instance_valid(e.map_switcher.fresh_copy_dialog):e.map_switcher.fresh_copy_dialog.hide();await frames(3)
	# Keep first source untouched, create a second independent bundled copy, then select original via actual picker.
	var original_label:String=str(e.authoring.doc.name)
	check("second private copy independently created",e.map_switcher.import_fresh_copy(e,str(testing.id)) and e.map_switcher.current_file!=file)
	var picker:OptionButton=e.map_switcher.selector;var wanted:=""
	for i in picker.item_count:
		if str(picker.get_item_metadata(i))==file:wanted=picker.get_item_text(i)
	if not check("actual map picker returns to first saved draft",not wanted.is_empty() and await popup_choose(picker,wanted) and await wait_for(func():return e.map_switcher.current_file==file),[wanted,e.map_switcher.current_file]):done();return
	await frames(8)
	check("map picker preserves first original draft",e.authoring._fingerprint(e.authoring.doc)==before_doc and str(e.authoring.doc.name)==original_label)
	before_rev=e.authoring.edit_revision
	for pair in [[KEY_R,"draw_road"],[KEY_T,"draw_terrain"],[KEY_P,"place:house"],[KEY_M,"place_marker"],[KEY_H,"pan"],[KEY_B,"select_box"],[KEY_V,"move_prop"]]:
		await key_code(pair[0]);check("actual tool shortcut "+str(pair[1]),e.tool_name==pair[1],e.tool_name)
	check("tool selection alone never commits map changes",e.authoring.edit_revision==before_rev and e.authoring._fingerprint(e.authoring.doc)==before_doc)
	await key_code(KEY_R);await focus(e,Vector2(625,219),.25)
	await click_m(Vector2(610,170));check("actual draft point present",e.draft_points.size()==1,e.draft_points)
	check("draft actions replace history without clipping",e.finish_button.visible and e.cancel_button.visible and not e.canvas_undo.visible and e.root_ui.get_node("BuilderHeader").get_global_rect().encloses(e.finish_button.get_global_rect()) and e.root_ui.get_node("BuilderHeader").get_global_rect().encloses(e.cancel_button.get_global_rect()))
	await key_code(KEY_ESCAPE);check("actual Esc clears draft with no source commit",e.draft_points.is_empty() and e.authoring._fingerprint(e.authoring.doc)==before_doc)
	await key_code(KEY_V)
	await capture("toolbar-after-1440")
	await press_button(find_menu(e,"DrawToolsMenu"));await frames(4);await capture("toolbar-draw-open");find_menu(e,"DrawToolsMenu").get_popup().hide();await frames(3)
	check("actual Events top button opens hub",await press_named(e,"OpenEventsHub") and e.settings_tabs.current_tab==2)
	await focus(e,Vector2(625,219),.2)
	check("actual CreateRace opens stage guide",await press_named(e,"CreateRace") and e.event_guide.panel.visible)
	await click_m(Vector2(585,219));check("actual stage receives map start",e.draft_points.size()==1,e.draft_points)
	await capture("toolbar-event-stage")
	await press_button(e.event_guide.cancel);check("guide Cancel clears draft",not e.event_guide.panel.visible and e.draft_points.is_empty())
	await key_code(KEY_V)
	await resize_window(Vector2i(960,600));await focus(e,Vector2(625,219),.2)
	check("compact rendered maintains unobstructed map",top_geometry(e,"compact-scaled"));await capture("toolbar-after-960")
	# Force the test viewport's logical dimensions to 960 (separate from
	# the normal game settings' virtual 1440 scaled-to-window output).
	var base_scale:Vector2i=root.content_scale_size
	root.content_scale_size=Vector2i(960,600);await frames(15);e._layout_workspace();await focus(e,Vector2(625,219),.2)
	print("DIRECT COMPACT ",root.get_visible_rect()," content_scale ",root.content_scale_size)
	check("true narrower logical layout leaves map unobstructed",top_geometry(e,"compact-logical"));await capture("toolbar-after-logical-960")
	root.content_scale_size=Vector2i(800,600);await resize_window(Vector2i(800,600));await frames(15);e._layout_workspace();await frames(4)
	var narrow_header:Control=e.root_ui.get_node("BuilderHeader")
	check("very narrow header and zoom reflow without overlap",root.get_visible_rect().size.x<=800.5 and top_geometry(e,"narrow-logical") and e.canvas_bar.position.y>=narrow_header.get_rect().end.y,[narrow_header.get_rect(),e.canvas_bar.get_rect()])

	root.content_scale_size=base_scale;await resize_window(Vector2i(1440,900));e._layout_workspace();await frames(8)
	# Create an actual reversible source change then Save using top button. A fresh copy never publishes PLAY.
	var oldprops:int=e.authoring.doc.props.size()
	await key_code(KEY_P);await focus(e,Vector2(625,219),.25);await click_m(Vector2(625,190));await frames(5)
	if not check("actual scenery placement dirty draft",e.authoring.doc.props.size()==oldprops+1 and e.authoring.dirty,[oldprops,e.authoring.doc.props.size()]):done();return
	var wanted_prop:String=str(e.authoring.doc.props[-1].id)
	check("merged header Undo removes actual new prop",await press_named(e,"CanvasUndo") and e.authoring.doc.props.size()==oldprops)
	check("merged header Redo restores actual new prop",await press_named(e,"CanvasRedo") and e.authoring.doc.props.size()==oldprops+1 and not e.authoring.prop_at_id(wanted_prop).is_empty())
	if not check("actual Save button available",await press_named(e,"SaveMapButton")):done();return
	check("actual native Save completed local draft",await wait_for(func():return not e.authoring.dirty and not e._loading().busy()),e.authoring.dirty)
	var saved_sha:=FileAccess.get_sha256(saved_path);check("actual private source saved",saved_sha!=sha)
	if not check("actual top Test Drive button",await press_named(e,"TestDriveButton")):done();return
	if not check("real F6 custom runtime launched",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete and not root.get_node("LoadingOverlay").busy())):done();return
	var game:Node=current_scene
	check("initial_stream_ready_before_F6_input",game.ground.pending.is_empty() and game.vehicle.is_physics_processing());check("actual sandbox",game.map_test_drive and not game.vehicle_ownership.persist_enabled)
	await key_code(KEY_F6)
	if not check("actual F6 returns to same saved map",await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready and not root.get_node("LoadingOverlay").busy())):done();return
	e=current_scene.native_world_editor;await frames(12)
	check("saved map reopens exact new prop",e.map_switcher.current_file==file and not e.authoring.prop_at_id(wanted_prop).is_empty() and FileAccess.get_sha256(saved_path)==saved_sha)
	sha=saved_sha
	check("map pointer/career/draft unchanged",FileAccess.get_sha256(Pub.MANIFEST)==pointer and (FileAccess.get_sha256(Economy.SAVE_PATH) if FileAccess.file_exists(Economy.SAVE_PATH) else "")==career and FileAccess.get_sha256(saved_path)==sha)
	done()
