extends SceneTree
## Actual GPU parity + interaction regression for unchanged full-fit
## lane/junction ink using the real Crown Harbor authored graph.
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
	if folder.is_empty():folder=OS.get_user_data_dir().path_join("fit-diagnostic-raster-qa")
	DirAccess.make_dir_recursive_absolute(folder)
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
	var g:Node=editor.gizmos
	print("DIAGNOSTIC STATUS ",g._diagnostic_key()," source=",g.fit_diagnostic_source.visible," cache=",g.fit_diagnostic_cache.ready_cache," selection=",g.selected)
	if g._diagnostic_key().is_empty():printerr("FAIL cache not eligible");quit(1);return
	g.set_process(false);g.fit_diagnostic_cache.invalidate();g._fit_diagnostic_key=[];g.fit_diagnostic_source.hide();g.queue_redraw();await wait_seconds(.4)
	var baseline:Dictionary=await measure("baseline_idle",1.2);await RenderingServer.frame_post_draw;var original_image:=root.get_texture().get_image();original_image.save_png(folder.path_join("baseline.png"))
	g.set_process(true);var stop:=Time.get_ticks_msec()+15000
	while not g.fit_diagnostic_cache.ready_cache and Time.get_ticks_msec()<stop:await process_frame
	if not g.fit_diagnostic_cache.ready_cache:printerr("FAIL fit diagnostic cache missing");quit(1);return
	await wait_seconds(.3);var cached:Dictionary=await measure("cached_idle",1.2);await RenderingServer.frame_post_draw;var cached_image:=root.get_texture().get_image();cached_image.save_png(folder.path_join("cached.png"))
	if float(cached.draw_mean)>.35*float(baseline.draw_mean) or g.fit_diagnostic_source.visibility_layer!=0 or not parity(original_image,cached_image):printerr("FAIL raster did not preserve ink or remove redundant draw calls");quit(1);return
	var center:Vector2=editor.canvas_rect.get_center();push_button(MOUSE_BUTTON_RIGHT,true,center)
	await measure("cached_pan",2.0,func(_i:int,t:float):motion(center,Vector2(cos(t*3.0),sin(t*4.0))*2.0,MOUSE_BUTTON_MASK_RIGHT));push_button(MOUSE_BUTTON_RIGHT,false,center)
	if not g.fit_diagnostic_cache.ready_cache:printerr("FAIL fit pan invalidated cache");quit(1);return
	g.set_selection({"kind":"road","index":0});await wait_seconds(.3)
	if g.fit_diagnostic_cache.ready_cache or g.fit_diagnostic_source.visible:printerr("FAIL selected road does not restore vectors");quit(1);return
	g.set_selection({});stop=Time.get_ticks_msec()+15000
	while not g.fit_diagnostic_cache.ready_cache and Time.get_ticks_msec()<stop:await process_frame
	if not g.fit_diagnostic_cache.ready_cache:printerr("FAIL clear selection did not restore cache");quit(1);return
	g.show_lanes=false;g.show_junctions=false;g.queue_redraw();await wait_seconds(.3)
	if g.fit_diagnostic_cache.ready_cache or g.fit_diagnostic_source.visible:printerr("FAIL overlay toggle did not invalidate");quit(1);return
	g.show_lanes=true;g.show_junctions=true;g.queue_redraw();await wait_seconds(.3)
	stop=Time.get_ticks_msec()+15000
	while not g.fit_diagnostic_cache.ready_cache and Time.get_ticks_msec()<stop:await process_frame
	var old_key:Array=g._fit_diagnostic_key.duplicate(true)
	var road:Dictionary=editor.authoring.doc.roads[0].duplicate(true)
	var ids:Array[String]=[str(road.id)]
	if not editor.authoring.bulk_properties(ids,"roads",{"width":float(road.width)+1.0}):printerr("FAIL actual road edit");quit(1);return
	editor._refresh_authoring()
	stop=Time.get_ticks_msec()+30000
	while (not editor.traffic_preview.is_current() or not g.fit_diagnostic_cache.ready_cache or g._fit_diagnostic_key==old_key) and Time.get_ticks_msec()<stop:await process_frame
	if not editor.traffic_preview.is_current() or not g.fit_diagnostic_cache.ready_cache or g._fit_diagnostic_key==old_key:printerr("FAIL edited topology stale raster");quit(1);return
	var changed_key:Array=g._fit_diagnostic_key.duplicate(true)
	editor._undo();stop=Time.get_ticks_msec()+30000
	while (not editor.traffic_preview.is_current() or not g.fit_diagnostic_cache.ready_cache or g._fit_diagnostic_key==changed_key) and Time.get_ticks_msec()<stop:await process_frame
	if not editor.traffic_preview.is_current() or not g.fit_diagnostic_cache.ready_cache or g._fit_diagnostic_key==changed_key or editor.authoring.road_at_id(str(road.id))!=road:printerr("FAIL undo topology stale raster");quit(1);return
	camera_at(detail_center,.29);await wait_seconds(.7)
	if g.fit_diagnostic_cache.ready_cache or g.fit_diagnostic_source.visible:printerr("FAIL zoom in does not restore vectors");quit(1);return
	await measure("close_original",1.2)
	if FileAccess.get_sha256(Publication.MANIFEST)!=pointer_sha:printerr("FAIL active map changed");quit(1);return
	print("CROWN DIAGNOSTIC RASTER: PASS");quit()
func parity(a:Image,b:Image)->bool:
	if a.get_size()!=b.get_size() or a.is_empty() or b.is_empty():return false
	a.convert(Image.FORMAT_RGBA8);b.convert(Image.FORMAT_RGBA8)
	var left:=a.get_data();var right:=b.get_data();var total:int=0;var high:int=0;var same:int=0
	for i in range(0,left.size(),4):
		var delta:=maxi(absi(left[i]-right[i]),maxi(absi(left[i+1]-right[i+1]),absi(left[i+2]-right[i+2])))
		total+=delta;high+=int(delta>32);same+=int(delta==0)
	var pixels:=left.size()/4.0
	print("PIXEL PARITY mean=",total/pixels," over32=",high/pixels," exact=",same/pixels)
	return total/pixels<1.5 and high/pixels<.01
