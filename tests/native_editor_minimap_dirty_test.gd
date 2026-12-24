extends SceneTree
## Actual native editor minimap: idle must retain its static ink, camera
## movement updates cheap outline only, source edits redraw static content.
const Publication=preload("res://scripts/world/world_publication.gd")
const Native=preload("res://scripts/dev/native_world_editor.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1

func frames(count:int=8)->void:
	for i in count:await process_frame

func counts(m)->Vector2i:
	return Vector2i(m.static_draw_count,m.camera_draw_count)

func idle(m,label:String)->void:
	await frames(8)
	var before:=counts(m)
	await frames(30)
	check(label,before==counts(m),[before,counts(m)])

func changed(m,before:Vector2i,label:String,static_expected:bool)->void:
	await frames(10)
	var after:=counts(m)
	check(label,(after.x>before.x if static_expected else after.x==before.x) and after.y>before.y,[before,after])

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var pointer:=FileAccess.get_sha256(Publication.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/minimap-dirty-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://minimap-dirty-%d.json"%Time.get_ticks_usec())
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(15)
	var editor:Variant=game.native_world_editor
	if not is_instance_valid(editor):
		editor=Native.new()
		editor.world=game.ground;editor.player=game.vehicle
		editor.driving_camera=get_first_node_in_group("player_camera")
		editor.traffic_network=game.ground.get_node("AmbientTraffic").network
		game.add_child(editor)
	check("real_testing_editor_opens",editor.open_editor())
	if not editor.active:quit(1);return
	var mini:Variant=editor.minimap
	await frames(15)
	check("real_minimap_static_and_camera_ink_draw",mini.static_draw_count>0 and mini.camera_draw_count>0,counts(mini))
	check("camera_ink_never_consumes_minimap_input",mini.get_node("CameraInk").mouse_filter==Control.MOUSE_FILTER_IGNORE)
	await idle(mini,"testing_idle_redraws_neither_static_nor_camera_ink")
	var before:=counts(mini)
	editor.editor_camera.global_position+=Vector2(800,500)
	editor._position_camera_canvas();editor._update_view(true)
	await changed(mini,before,"testing_pan_redraws_camera_outline_only",false)
	before=counts(mini)
	editor._set_zoom(editor.editor_camera.zoom.x*1.2,editor.canvas_rect.get_center())
	await changed(mini,before,"testing_zoom_redraws_camera_outline_only",false)
	# The actual overview texture is updated in its own viewport. Reuse its
	# live reference: no static minimap command rebuild for texture content.
	before=counts(mini)
	editor.overview_renderer.refresh()
	await frames(12)
	check("overview_texture_refresh_does_not_redraw_minimap",counts(mini)==before,[before,counts(mini)])
	before=counts(mini)
	check("real_catalog_selection_opens_haven",editor.map_switcher.open_catalog(editor,"haven-reach.world.json"))
	await changed(mini,before,"source_map_switch_redraws_both_ink_layers",true)
	check("actual_dense_haven_source",editor.map_switcher.custom and str(editor.authoring.doc.name)=="Haven Reach" and editor.authoring.doc.props.size()>3000)
	await idle(mini,"haven_idle_redraws_neither_static_nor_camera_ink")
	before=counts(mini)
	var click:=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT;click.pressed=true
	click.position=mini.map_rect().position+mini.map_rect().size*Vector2(.33,.57)
	mini._gui_input(click)
	check("actual_minimap_click_navigates",editor.editor_camera.global_position.distance_to(mini.extent_m()*20.0*Vector2(.33,.57))<1.0)
	await changed(mini,before,"click_navigation_changes_camera_only",false)
	before=counts(mini)
	var drag:=InputEventMouseMotion.new()
	drag.button_mask=MOUSE_BUTTON_MASK_LEFT
	drag.position=mini.map_rect().position+mini.map_rect().size*Vector2(.68,.29)
	mini._gui_input(drag)
	check("actual_minimap_drag_navigates",editor.editor_camera.global_position.distance_to(mini.extent_m()*20.0*Vector2(.68,.29))<1.0)
	await changed(mini,before,"drag_navigation_changes_camera_only",false)
	# Real authoring APIs increment the source session revision.
	before=counts(mini)
	var road:String=editor.authoring.add_road(Vector2(32,40),Vector2(62,40))
	check("road_edit_commits_source",not road.is_empty(),editor.authoring.last_error)
	editor._refresh_authoring()
	await changed(mini,before,"road_edit_redraws_static_ink",true)
	before=counts(mini)
	var region_points: Array[Vector2]=[Vector2(32,58),Vector2(62,58),Vector2(47,82)]
	var region:String=editor.authoring.add_region(region_points,"grass")
	check("region_edit_commits_source",not region.is_empty(),editor.authoring.last_error)
	editor._refresh_authoring()
	await changed(mini,before,"region_edit_redraws_static_ink",true)
	var race:Dictionary=editor.authoring.doc.races[0]
	var old_start:=Vector2(race.points[0].x,race.points[0].y)
	var next:=Vector2(race.points[1].x,race.points[1].y)
	before=counts(mini)
	check("race_start_edit_commits_source",editor.authoring.move_race_point(str(race.id),0,old_start+(next-old_start).normalized()))
	editor._refresh_authoring()
	await changed(mini,before,"race_start_edit_redraws_static_ink",true)
	before=counts(mini)
	check("undo_restores_source",editor.authoring.undo())
	editor._refresh_authoring()
	await changed(mini,before,"undo_redraws_static_ink",true)
	before=counts(mini)
	check("redo_restores_source",editor.authoring.redo())
	editor._refresh_authoring()
	await changed(mini,before,"redo_redraws_static_ink",true)
	before=counts(mini)
	editor._set_layer(false,"roads")
	await changed(mini,before,"layer_context_redraws_static_ink",true)
	before=counts(mini)
	editor._set_layer(true,"roads")
	await changed(mini,before,"restoring_layer_context_redraws_static_ink",true)
	before=counts(mini)
	var title:String=editor.authoring.doc.name
	editor.authoring.doc.name=title+" QA"
	await changed(mini,before,"map_title_dirty_without_full_source_hash",true)
	before=counts(mini)
	editor.authoring.doc.name=title
	await changed(mini,before,"map_title_restored",true)
	var old_size:Vector2=mini.size
	before=counts(mini)
	mini.size=old_size+Vector2(16,12)
	await changed(mini,before,"minimap_size_dirty",true)
	mini.size=old_size
	await frames(10)
	await idle(mini,"haven_idle_after_edits_stays_cached")
	before=counts(mini)
	editor.authoring.discard_changes()
	editor.map_switcher.restore(editor)
	editor._refresh_authoring();editor._fit_map()
	await changed(mini,before,"return_to_testing_redraws_both_ink_layers",true)
	await idle(mini,"returned_testing_idle_stays_cached")
	check("testing_pointer_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==pointer)
	editor.close_editor()
	print("NATIVE EDITOR MINIMAP DIRTY: %s"%["PASS" if failures==0 else "FAIL (%d)"%failures])
	quit(0 if failures==0 else 1)
