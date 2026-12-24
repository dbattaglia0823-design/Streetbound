extends SceneTree
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:=0
var captures:=""
var baseline:=false
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func settle(frames:int=8)->void:
	for i in frames:await process_frame
func capture(label:String)->void:
	if captures.is_empty():return
	await RenderingServer.frame_post_draw
	var name: String=("before_" if baseline else "after_")+label+".png"
	check("capture_"+name,root.get_texture().get_image().save_png(captures.path_join(name))==OK)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	baseline="--baseline" in OS.get_cmdline_user_args()
	captures=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	root.size=Vector2i(1440,900)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://race-label-test-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://race-label-test-recovery-%d.json"%Time.get_ticks_usec())
	var pointer_hash:=FileAccess.get_sha256(Publication.MANIFEST)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(scene)
	await settle(12)
	var e=scene.native_world_editor
	check("actual_haven_catalog_editor_open",e.active and e.map_switcher.open_catalog(e,"haven-reach.world.json") and e.map_switcher.custom)
	if failures>0:quit(1);return
	await settle(12)
	var races:Array=e.authoring.doc.races
	var source_hash:=JSON.stringify(races).sha256_text()
	var race:Dictionary={}
	e._choose_tool("move_prop");e.source_id="";e._refresh_authoring();e._fit_map()
	await settle()
	var fit_zoom:float=e.editor_camera.zoom.x
	check("actual_haven_full_fit",fit_zoom<.065 and races.size()>2,fit_zoom)
	for r in races:
		if str(r.mode)=="sprint" and r.points.size()>=3:race=r;break
	check("authored_sprint_for_gate_picking",not race.is_empty(),race.get("name",""))
	if race.is_empty():quit(1);return
	await capture("full_fit")
	if not baseline:
		var count:=0
		var detail_count:=0
		var labels_valid:=true
		for r in races:
			for i in r.points.size():
				var fit_label:String=e.gizmos.race_gate_label(r,i,false,fit_zoom)
				var close_label:String=e.gizmos.race_gate_label(r,i,false,.12)
				var focused_label:String=e.gizmos.race_gate_label(r,i,true,.12)
				if not close_label.is_empty():count+=1
				if not focused_label.is_empty():detail_count+=1
				labels_valid=labels_valid and fit_label.is_empty() and e.gizmos.race_gate_label(r,i,true,fit_zoom).is_empty()
				labels_valid=labels_valid and (close_label==str(r.name) if i==0 else close_label.is_empty())
				labels_valid=labels_valid and (focused_label==str(r.name) if i==0 else not focused_label.contains(str(r.name)))
		check("full_fit_no_race_labels_zoomed_start_exactly_once",labels_valid and count==races.size(),[count,races.size(),detail_count])
		check("zoom_threshold_and_smaller_font",e.gizmos.race_gate_label(race,0,false,.064).is_empty() and e.gizmos.race_gate_label(race,0,false,.065)==str(race.name) and e.gizmos.RACE_LABEL_FONT==10)
	var p:=Vector2(float(race.points[0].x),float(race.points[0].y))*20.0
	e.editor_camera.global_position=p;e.editor_camera.zoom=Vector2.ONE*.12
	e._position_camera_canvas();e._update_view(true)
	await settle(10)
	await capture("close_start")
	# Geometry and controls remain independent of label visibility.
	var hits:=true
	for i in [0,1,race.points.size()-1]:
		var at:=Vector2(race.points[i].x,race.points[i].y)*20
		var got:Dictionary=e._pick_race_handle(at)
		hits=hits and str(got.get("id",""))==str(race.id) and int(got.get("index",-1))==i
	check("start_checkpoint_finish_have_real_pick_handles",hits)
	var at:=Vector2(race.points[1].x,race.points[1].y)*20
	e.editor_camera.global_position=at;e._position_camera_canvas();e._update_view(true)
	e._source_click(at)
	check("real_checkpoint_selection_enters_edit_drag",str(e.pending_drag.get("kind",""))=="race_point" and e.source_id==str(race.id) and e.source_anchor==1 and e.details.text.contains(str(race.name)),e.pending_drag)
	e._cancel_gesture()
	check("no_race_data_or_active_map_changes",JSON.stringify(e.authoring.doc.races).sha256_text()==source_hash and FileAccess.get_sha256(Publication.MANIFEST)==pointer_hash)
	e.close_editor()
	print("NATIVE RACE LABELS: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
