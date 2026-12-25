extends SceneTree
## Actual rendered 2048×1113 Crown transaction workload. Use a new isolated
## HOME/STREETBOUND_QA_PROFILE for every run; edits and save/reopen use a
## private map copy and never publish. Compare identical workloads/revisions.
const Publication=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
var editor:Node
var scene:Node
var frame_samples:=PackedFloat64Array()
var last_frame:=0
func track_frame():
	var now:=Time.get_ticks_usec()
	if last_frame>0:frame_samples.append((now-last_frame)/1000.0)
	last_frame=now
func _initialize()->void:call_deferred("run")
func wait_seconds(seconds:float)->void:
	var start:=Time.get_ticks_usec()
	while (Time.get_ticks_usec()-start)/1e6<seconds:await process_frame
func push_button(index:MouseButton,pressed:bool,p:Vector2)->void:
	var ev:=InputEventMouseButton.new();ev.position=p;ev.button_index=index;ev.pressed=pressed
	root.push_input(ev,true)
func motion(p:Vector2,delta:Vector2,mask:int)->void:
	var ev:=InputEventMouseMotion.new();ev.position=p;ev.relative=delta;ev.button_mask=mask
	root.push_input(ev,true)
func camera_at(p:Vector2,zoom:float)->void:
	editor.editor_camera.zoom=Vector2.ONE*zoom
	editor.editor_camera.global_position=p*20.0
	editor._position_camera_canvas();editor._update_view(true)
func percentile(values:PackedFloat64Array,p:float)->float:return values[clampi(ceili(values.size()*p)-1,0,values.size()-1)]
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if DisplayServer.get_name()=="headless" or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or folder.is_empty():quit(1);return
	var pointer_sha:=FileAccess.get_sha256(Publication.MANIFEST)
	var identity:="crown-harbor.world.json"
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://perf-map-library")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://perf-map-recovery.json")
	var resolution:=OS.get_environment("STREETBOUND_EDITOR_BENCH_RES").split("x")
	root.size=Vector2i(int(resolution[0]),int(resolution[1])) if resolution.size()==2 else Vector2i(2048,1113)
	scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	editor=scene.native_world_editor
	Engine.max_fps=0
	if DisplayServer.get_name()!="headless":DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await wait_seconds(1.0)
	if not editor.active or not editor.source_ready or not editor.map_switcher.open_catalog(editor,identity):printerr("FAIL open actual editor");quit(1);return
	var deadline:=Time.get_ticks_msec()+90000
	while not editor.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	if not editor.traffic_preview.is_current():printerr("FAIL actual preview loading");quit(1);return

	editor._fit_map();await wait_seconds(1.0)
	var target:Dictionary=editor.authoring.prop_at_id("prop-ch-row-1020-900-south-24-15-13").duplicate(true)
	var road:Dictionary=editor.authoring.doc.roads[0].duplicate(true)
	var region:Dictionary=editor.authoring.doc.regions[10].duplicate(true)
	print("TARGETS ",target.id," road=",road.id," region=",region.id)
	camera_at(Vector2(target.x,target.y),.55);await wait_seconds(.5)
	editor._choose_tool("move_prop")
	var at:=Vector2(target.x,target.y)*20.0
	var screen:Vector2=root.canvas_transform*at
	print("PICK ",editor.canvas_rect," screen=",screen," world=",editor._event_world_position(screen)," at=",at," hit=",editor._selection_hit(at)," prop=",editor._pick_source_prop(at)," available=",editor._canvas_pointer_available(screen))
	var initial:Dictionary=editor.authoring.doc.duplicate(true)
	process_frame.connect(track_frame)
	for count in 3:
		await wait_seconds(.3)
		push_button(MOUSE_BUTTON_LEFT,true,screen)
		if editor.pending_drag.is_empty():printerr("FAIL mouse press ",editor.pending_drag," marquee=",editor.marquee_tracking," selected=",editor.source_id);quit(1);return
		motion(screen+Vector2(35,20),Vector2(35,20),MOUSE_BUTTON_MASK_LEFT)
		await process_frame
		var start:=Time.get_ticks_usec()
		push_button(MOUSE_BUTTON_LEFT,false,screen+Vector2(35,20))
		print("TRANSACTION prop release ",(Time.get_ticks_usec()-start)/1000.0)
		if editor.authoring.doc==initial:printerr("FAIL no move");quit(1);return
		var changed:Dictionary=editor.authoring.doc.duplicate(true)
		await process_frame
		start=Time.get_ticks_usec();editor._undo();print("TRANSACTION undo ",(Time.get_ticks_usec()-start)/1000.0)
		if editor.authoring.doc!=initial:printerr("FAIL undo");quit(1);return
		await process_frame
		start=Time.get_ticks_usec();editor._redo();print("TRANSACTION redo ",(Time.get_ticks_usec()-start)/1000.0)
		if editor.authoring.doc!=changed:printerr("FAIL redo");quit(1);return
		await process_frame
		editor._undo();await wait_seconds(.2)
	var start:=Time.get_ticks_usec()
	editor.source_id=str(target.id)
	editor.angle_snap_degrees=0
	editor._rotate_selected(15.0)
	print("TRANSACTION rotation ",(Time.get_ticks_usec()-start)/1000.0)
	if editor.authoring.doc==initial:printerr("FAIL rotation");quit(1);return
	editor._undo();await wait_seconds(.3)
	# real saved authoring transaction through the same editor release handler
	for category in ["road","region_point"]:
		var item:Dictionary=road if category=="road" else region
		var index:int=1
		var p:=Vector2(item.points[index].x,item.points[index].y)*20.0
		editor.source_id=str(item.id);editor.source_anchor=index
		editor.pending_drag={"kind":category,"id":item.id,"index":index,"from":p,"grab":p,"to":p+Vector2(80,80)}
		start=Time.get_ticks_usec();editor._finish_source_drag(p+Vector2(80,80));print("TRANSACTION "+category+" release ",(Time.get_ticks_usec()-start)/1000.0)
		if editor.authoring.doc==initial:printerr("FAIL shape commit ",category);quit(1);return
		await wait_seconds(.3)
		start=Time.get_ticks_usec();editor._undo();print("TRANSACTION "+category+" undo ",(Time.get_ticks_usec()-start)/1000.0);await wait_seconds(.3)
		if editor.authoring.doc!=initial:printerr("FAIL shape undo ",category);quit(1);return
	# Persist one edited pose, check synchronous journal bytes, save and reopen the
	# isolated map (not publish) through the same native save code.
	editor.source_id=str(target.id);editor._rotate_selected(15.0)
	var desired:String=editor.authoring._fingerprint(editor.authoring.doc)
	var file:String=editor.map_switcher.current_file
	var journal_path:="user://perf-map-library/"+file+".draft.json"
	var journal:Variant=Library.read_recovery(journal_path).get("doc")
	if not journal is Dictionary or editor.authoring._fingerprint(journal)!=desired:printerr("FAIL durable journal ",journal_path);quit(1);return
	start=Time.get_ticks_usec()
	if not editor.map_switcher.save_current(editor,false):printerr("FAIL save");quit(1);return
	print("TRANSACTION save ",(Time.get_ticks_usec()-start)/1000.0)
	if not editor.map_switcher.open_saved(editor,file) or editor.authoring._fingerprint(editor.authoring.doc)!=desired or editor.authoring.dirty or FileAccess.get_sha256(Publication.MANIFEST)!=pointer_sha:printerr("FAIL reload/pointer");quit(1);return
	process_frame.disconnect(track_frame)
	frame_samples.sort();var n:=maxi(1,ceili(frame_samples.size()*.01));var total:=0.0
	for i in range(frame_samples.size()-n,frame_samples.size()):total+=frame_samples[i]
	print("TRANSACTION FRAME ",JSON.stringify({"count":frame_samples.size(),"p50":percentile(frame_samples,.5),"p95":percentile(frame_samples,.95),"p99":percentile(frame_samples,.99),"low1":1000.0*n/total}))
	print("TRANSACTIONS PASS")
	quit(0)
