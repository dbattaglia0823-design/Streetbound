extends SceneTree
## Actual rendered Crown versus Haven Map Builder deterministic interaction
## probe. Identical display and pointer workload; different actual geometry.
## Always use an isolated profile. No production publication.
const Publication=preload("res://scripts/world/world_publication.gd")
var editor:Node
var scene:Node
var failures:=0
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
func measure(label:String,span:float,action:Callable=Callable(),tick_hz:float=60.0)->Dictionary:
	var start:=Time.get_ticks_usec();var last:=start;var next_tick:=start;var frames:=PackedFloat64Array();var events:=PackedFloat64Array()
	var total_draws:=0;var peak_draws:=0;var peak_objs:=0;var index:=0
	var cache:Node=editor.gizmos.get("scenery_cache")
	var initial_builds:int=cache.builds if is_instance_valid(cache) else 0
	var initial_hits:int=cache.hits if is_instance_valid(cache) else 0
	var initial_road:int=editor.gizmos.draft_road_rebuild_count;var initial_junction:int=editor.gizmos.draft_junction_redraw_count;var initial_alley:int=editor.gizmos.draft_alley_redraw_count
	var initial_redraw:int=editor.gizmos.static_redraw_count;var initial_refresh:int=editor.full_refresh_count;var initial_drag:int=editor.gizmos.drag_redraw_count
	while (last-start)/1e6<span:
		await process_frame
		var now:=Time.get_ticks_usec()
		frames.append((now-last)/1000.0);last=now
		var dc:=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME));total_draws+=dc;peak_draws=maxi(peak_draws,dc)
		peak_objs=maxi(peak_objs,int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
		if action.is_valid() and now>=next_tick:
			var prior:=Time.get_ticks_usec()
			action.call(index,float(now-start)/1e6)
			events.append((Time.get_ticks_usec()-prior)/1000.0)
			index+=1;next_tick=now+int(1e6/tick_hz)
	frames.sort();events.sort()
	var low:=0.0;var low_n:=maxi(1,ceili(frames.size()*.01))
	for i in range(frames.size()-low_n,frames.size()):low+=frames[i]
	var result:Dictionary={"phase":label,"frames":frames.size(),"elapsed_s":float(last-start)/1e6,"fps":frames.size()*1e6/float(last-start),"median_ms":percentile(frames,.5),"p95_ms":percentile(frames,.95),"p99_ms":percentile(frames,.99),"one_percent_low_fps":1000.0*low_n/low,"event_count":events.size(),"event_median_ms":percentile(events,.5) if not events.is_empty() else 0.0,"event_p95_ms":percentile(events,.95) if not events.is_empty() else 0.0,"draw_mean":float(total_draws)/frames.size(),"draw_peak":peak_draws,"objects":peak_objs,"gizmo_redraws":editor.gizmos.static_redraw_count-initial_redraw,"full_refreshes":editor.full_refresh_count-initial_refresh,"drag_redraws":editor.gizmos.drag_redraw_count-initial_drag,"zoom":editor.editor_camera.zoom.x}
	result.merge({"road_rebuilds":editor.gizmos.draft_road_rebuild_count-initial_road,"junction_repaints":editor.gizmos.draft_junction_redraw_count-initial_junction,"alley_repaints":editor.gizmos.draft_alley_redraw_count-initial_alley})
	cache=editor.gizmos.get("scenery_cache")
	if is_instance_valid(cache):result.merge({"cache_builds":cache.builds-initial_builds,"cache_hits":cache.hits-initial_hits,"cache_ready":cache.cache_ready,"cache_density":cache.density,"cache_last_build_ms":cache.last_build_ms,"cache_layers":cache.entries.size()})
	print("EDITOR PERF ",JSON.stringify(result))
	return result
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if DisplayServer.get_name()=="headless" or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or folder.is_empty():quit(1);return
	var pointer_sha:=FileAccess.get_sha256(Publication.MANIFEST)
	var haven:bool="--haven" in OS.get_cmdline_user_args()
	var identity:="haven-reach.world.json" if haven else "crown-harbor.world.json"
	var detail_center:=Vector2(775,960) if haven else Vector2(1105,1125)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://perf-map-library")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://perf-map-recovery.json")
	var resolution:=OS.get_environment("STREETBOUND_EDITOR_BENCH_RES").split("x")
	root.size=Vector2i(int(resolution[0]),int(resolution[1])) if resolution.size()==2 else Vector2i(2048,1113)
	scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	editor=scene.native_world_editor
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await wait_seconds(1.0)
	var started:=Time.get_ticks_usec()
	if not editor.active or not editor.source_ready or not editor.map_switcher.open_catalog(editor,identity):printerr("FAIL open actual editor");quit(1);return
	var open_ms:=float(Time.get_ticks_usec()-started)/1000.0
	var deadline:=Time.get_ticks_msec()+90000
	while not editor.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	if not editor.traffic_preview.is_current():printerr("FAIL actual preview loading");quit(1);return
	editor._fit_map()
	if "--bench-live" in OS.get_cmdline_user_args():
		editor.gizmos.set_process(false)
		var cache:Node=editor.gizmos.get("scenery_cache")
		if is_instance_valid(cache):cache.invalidate()
	await wait_seconds(1.0)
	print("EDITOR SETUP ",JSON.stringify({"map":identity,"open_ms":open_ms,"roads":editor.authoring.doc.roads.size(),"props":editor.authoring.doc.props.size(),"markers":editor.authoring.doc.markers.size(),"graph":editor.gizmos.network.edges.size(),"minimap_visible":editor.minimap.visible,"canvas":str(editor.canvas_rect),"zoom":editor.editor_camera.zoom.x,"adapter":RenderingServer.get_video_adapter_name(),"resolution":str(root.size)}))
	var results:Array=[]
	results.append(await measure("full_idle",3.0))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join("whole.png"))
	var center:Vector2=editor.canvas_rect.get_center()
	push_button(MOUSE_BUTTON_RIGHT,true,center)
	results.append(await measure("full_pan",3.0,func(_i:int,t:float):
		motion(center,Vector2(cos(t*3.0),sin(t*4.0))*2.0,MOUSE_BUTTON_MASK_RIGHT)))
	push_button(MOUSE_BUTTON_RIGHT,false,center)
	camera_at(detail_center,.29);await wait_seconds(.7)
	results.append(await measure("close_idle",3.0))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join("close.png"))
	push_button(MOUSE_BUTTON_RIGHT,true,center)
	results.append(await measure("close_pan_zoom",3.0,func(i:int,t:float):
		motion(center,Vector2(cos(t*3.0),sin(t*2.0))*2.0,MOUSE_BUTTON_MASK_RIGHT)
		if i%15==0:push_button(MOUSE_BUTTON_WHEEL_UP if (i/15)%2==0 else MOUSE_BUTTON_WHEEL_DOWN,true,center)))
	push_button(MOUSE_BUTTON_RIGHT,false,center)
	# Select an actual attached storefront using native input transformation,
	# continuously move the cursor while held, then release and undo.
	var chosen:Dictionary={}
	for p in editor.authoring.doc.props:
		if str(p.get("assetPath","")).contains("ConnectedBuilding") and Vector2(p.x,p.y).distance_to(detail_center)<30 and str(editor._pick_source_prop(Vector2(p.x,p.y)*20).get("id",""))==str(p.id):
			chosen=p;break
	if chosen.is_empty():printerr("FAIL no real building");quit(1);return
	var at:=Vector2(chosen.x,chosen.y)*20.0
	camera_at(at/20.0,.55);await wait_seconds(.5)
	editor._choose_tool("move_prop")
	var screen:Vector2=root.canvas_transform*at
	var pick:Dictionary=editor._pick_source_prop(at)
	print("EDITOR DRAG TARGET ",chosen.id," pick=",pick," screen=",screen," tool=",editor.tool_name)
	if str(pick.get("id",""))!=str(chosen.id):printerr("FAIL selection fixture");quit(1);return
	var old:Dictionary=chosen.duplicate(true)
	var history_before:int=editor.authoring.history.size()
	var event_start:=Time.get_ticks_usec()
	push_button(MOUSE_BUTTON_LEFT,true,screen)
	var press_ms:=float(Time.get_ticks_usec()-event_start)/1000.0
	if editor.pending_drag.is_empty() or str(editor.pending_drag.id)!=str(chosen.id):printerr("FAIL real press did not begin drag ",editor.pending_drag);quit(1);return
	var state={"last":screen}
	var circular:=func(_i:int,t:float):
		var p:=screen+Vector2(28.0+sin(t*4.0)*22.0,16.0+cos(t*5.0)*17.0)
		motion(p,p-Vector2(state.last),MOUSE_BUTTON_MASK_LEFT)
		state.last=p
	results.append(await measure("building_drag",3.0,circular))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join("drag.png"))
	event_start=Time.get_ticks_usec()
	var release_at:=screen+Vector2(65,45)
	motion(release_at,release_at-Vector2(state.last),MOUSE_BUTTON_MASK_LEFT)
	push_button(MOUSE_BUTTON_LEFT,false,release_at)
	var release_ms:=float(Time.get_ticks_usec()-event_start)/1000.0
	var now:Dictionary=editor.authoring.prop_at_id(str(old.id))
	var commit_ok:bool=editor.pending_drag.is_empty() and editor.authoring.history.size()==history_before+1 and (Vector2(now.x,now.y).distance_to(Vector2(old.x,old.y))>.01 or float(now.rotation)!=float(old.rotation))
	event_start=Time.get_ticks_usec();editor._undo();var undo_ms:=float(Time.get_ticks_usec()-event_start)/1000.0
	var undo_ok:bool=editor.authoring.prop_at_id(str(old.id))==old
	print("EDITOR EDIT ",JSON.stringify({"press_ms":press_ms,"release_ms":release_ms,"undo_ms":undo_ms,"commit_ok":commit_ok,"undo_ok":undo_ok,"history_before":history_before,"pointer_restored":FileAccess.get_sha256(Publication.MANIFEST)==pointer_sha}))
	var stream:=FileAccess.open(folder.path_join("report.json"),FileAccess.WRITE);stream.store_string(JSON.stringify({"map":identity,"samples":results,"open_ms":open_ms,"press_ms":press_ms,"release_ms":release_ms,"undo_ms":undo_ms,"commit_ok":commit_ok,"undo_ok":undo_ok}));stream.close()
	print("CROWN HARBOR EDITOR PERFORMANCE: ","PASS" if commit_ok and undo_ok else "FAIL")
	quit(0 if commit_ok and undo_ok and FileAccess.get_sha256(Publication.MANIFEST)==pointer_sha else 1)
