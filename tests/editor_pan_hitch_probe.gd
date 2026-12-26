extends SceneTree
## Real mouse-pan repeatable timing probe against archived active or bundled map.
## Never save or publish; use isolated test profile.
const Publication=preload("res://scripts/world/world_publication.gd")
var editor:Node
var scene:Node
var failures:int=0
func _initialize()->void:call_deferred("run")
func settle(seconds:float)->void:
	var end:=Time.get_ticks_usec()+int(seconds*1000000)
	while Time.get_ticks_usec()<end:await process_frame
func button(pressed:bool,at:Vector2)->void:
	var event:=InputEventMouseButton.new()
	event.position=at;event.button_index=MOUSE_BUTTON_RIGHT;event.pressed=pressed
	root.push_input(event,true)
func move(at:Vector2,delta:Vector2)->void:
	var event:=InputEventMouseMotion.new()
	event.position=at;event.relative=delta;event.button_mask=MOUSE_BUTTON_MASK_RIGHT
	root.push_input(event,true)
func pctl(values:PackedFloat64Array,p:float)->float:return values[clampi(ceili(values.size()*p)-1,0,values.size()-1)]
func measure(label:String,seconds:float,pan:bool)->void:
	var at:Vector2=editor.canvas_rect.get_center()
	var start:=Time.get_ticks_usec();var last:=start;var next:=start;var index:=0
	var frames:=PackedFloat64Array();var spikes:int=0;var worst:float=0.0
	var road:int=editor.gizmos.draft_road_rebuild_count
	var junction:int=editor.gizmos.draft_junction_redraw_count
	var close:int=editor.gizmos.close_diagnostic_redraw_count
	var alley:int=editor.gizmos.draft_alley_redraw_count
	var redraw:int=editor.gizmos.static_redraw_count
	var tiles:int=editor.render_tiles.build_count
	var atlas:int=editor.overview_renderer.view_render_count if is_instance_valid(editor.overview_renderer) else 0
	if pan:button(true,at)
	while (last-start)/1000000.0<seconds:
		await process_frame
		var now:=Time.get_ticks_usec()
		var elapsed:=float(now-last)/1000.0;frames.append(elapsed);last=now
		if elapsed>=33.333:spikes+=1
		worst=maxf(worst,elapsed)
		if pan and now>=next:
			var phase:=float(now-start)/1000000.0
			move(at,Vector2(18.0*cos(phase*1.05),14.0*sin(phase*.93)))
			index+=1;next=now+16667
	if pan:
		button(false,at)
		if editor.map_switcher.custom and (editor.render_tiles.build_count!=tiles or editor.render_tiles.is_processing()):
			printerr("FAIL source-map pan kept building hidden baked tiles");failures+=1
		if editor.render_tiles.prewarm_compact_world and not editor.map_switcher.custom and editor.render_tiles.wanted.size()==editor.render_tiles.world.data.chunks.size() and (editor.render_tiles.build_count!=tiles or (is_instance_valid(editor.overview_renderer) and editor.overview_renderer.view_render_count!=atlas)):
			printerr("FAIL warmed compact map panning required a new detail tile or atlas capture");failures+=1
	frames.sort()
	var slowest:=maxi(1,ceili(frames.size()*.01));var low:=0.0
	for i in range(frames.size()-slowest,frames.size()):low+=frames[i]
	print("PAN METRICS ",JSON.stringify({"phase":label,"frames":frames.size(),"events":index,"mean_fps":frames.size()*1000000.0/float(last-start),"p50_ms":pctl(frames,.5),"p95_ms":pctl(frames,.95),"p99_ms":pctl(frames,.99),"max_ms":worst,"one_percent_low_fps":1000.0*slowest/low,"spikes_33ms":spikes,"road_rebuilds":editor.gizmos.draft_road_rebuild_count-road,"junction_repaints":editor.gizmos.draft_junction_redraw_count-junction,"alley_repaints":editor.gizmos.draft_alley_redraw_count-alley,"debug_repaints":editor.gizmos.close_diagnostic_redraw_count-close,"overlay_repaints":editor.gizmos.static_redraw_count-redraw,"tile_builds":editor.render_tiles.build_count-tiles,"atlas_captures":editor.overview_renderer.view_render_count-atlas if is_instance_valid(editor.overview_renderer) else 0}))
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if DisplayServer.get_name()=="headless" or profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):printerr("INVALID PROFILE ",OS.get_user_data_dir());quit(1);return
	var sha:=FileAccess.get_sha256(Publication.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://pan-qa-map-library")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://pan-qa-recovery.json")
	root.size=Vector2i(1600,900)
	scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);editor=scene.native_world_editor
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await settle(1.0)
	var warm_deadline:=Time.get_ticks_msec()+90000
	while (editor._loading().busy() or (not "--crown" in OS.get_cmdline_user_args() and editor.render_tiles.has_method("compact_world_warming") and editor.render_tiles.compact_world_warming())) and Time.get_ticks_msec()<warm_deadline:await process_frame
	if "--crown" in OS.get_cmdline_user_args():editor.map_switcher.open_catalog(editor,"crown-harbor.world.json")
	elif "--custom" in OS.get_cmdline_user_args():
		var copy:Dictionary=editor.authoring.doc.duplicate(true)
		editor.map_switcher.activate(editor,copy,"pan-qa-test.world.json",false)
	var deadline:=Time.get_ticks_msec()+90000
	while editor.map_switcher.custom and not editor.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	if (editor.map_switcher.custom and not editor.traffic_preview.is_current()) or not editor.active or not editor.source_ready:printerr("EDITOR FAILED");quit(1);return
	var where:=Vector2(float(editor.authoring.doc.world.width)*.5,float(editor.authoring.doc.world.height)*.5)
	if "--crown" in OS.get_cmdline_user_args():where=Vector2(1105,1125)
	editor.editor_camera.zoom=Vector2.ONE*.29
	editor.editor_camera.global_position=where*20.0
	editor._position_camera_canvas();editor._update_view(true)
	await settle(2.0)
	print("PAN FIXTURE ",JSON.stringify({"map":editor.authoring.doc.name,"custom":editor.map_switcher.custom,"roads":editor.authoring.doc.roads.size(),"props":editor.authoring.doc.props.size(),"zoom":editor.editor_camera.zoom.x,"gpu":RenderingServer.get_video_adapter_name(),"screen":str(root.size)}))
	await measure("idle",2.0,false)
	await measure("sweep",14.0,true)
	await settle(1.0)
	if FileAccess.get_sha256(Publication.MANIFEST)!=sha:printerr("FAIL manifest changed");quit(1);return
	print("EDITOR PAN PROBE ", "PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
