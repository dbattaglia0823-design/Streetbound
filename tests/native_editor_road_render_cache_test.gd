extends SceneTree
## Real native authoring scene, with direct paint-cache assertions that also
## work in the headless CI renderer. Display performance itself is measured
## separately with the real GL window.
const Pub=preload("res://scripts/world/world_publication.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Raster=preload("res://scripts/dev/editor_draft_scenery_cache.gd")
const Gizmos=preload("res://scripts/dev/native_world_editor_gizmos.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,details:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,details])
	if not ok:failures+=1
func counts(g)->Vector3i:
	return Vector3i(g.draft_road_rebuild_count,g.draft_junction_redraw_count,g.draft_alley_redraw_count)
func records(g)->Dictionary:
	var out:Dictionary={}
	for rows in g.preview_road_groups.values():
		for row in rows:out[str(row.id)]=row
	return out
func view_at(g,at:Vector2,screen:Vector2,zoom:float)->void:
	g.set_view(at,screen,zoom);g._prepare_static_road_paint()
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):printerr("FAIL isolated profile");quit(1);return
	var line:=PackedVector2Array([Vector2(-600,20),Vector2(-400,20),Vector2(-200,20),Vector2(200,20),Vector2(400,20),Vector2(600,20)])
	var runs:=Gizmos.viewport_runs(line,37.0,Rect2(-20,-20,40,80))
	check("long_crossing_keeps_original_vertices_exact_world_phase",runs.size()==1 and runs[0].path==line.slice(1,5) and is_equal_approx(float(runs[0].phase),237.0),runs)
	check("fully_remote_road_ink_excluded",Gizmos.viewport_runs(line,0.0,Rect2(2000,2000,100,100)).is_empty())
	check("zoom_in_contracts_contained_old_whole_map_bounds",Gizmos._cull_region_stale(Rect2(0,0,10000,8000),Rect2(4000,3000,1000,800),Rect2(3900,2900,1200,1000)))
	check("small_pan_within_overscan_does_not_rebuild",not Gizmos._cull_region_stale(Rect2(-100,-100,1200,1000),Rect2(5,5,1000,800),Rect2(-95,-95,1200,1000)))
	var sha:=FileAccess.get_sha256(Pub.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/road-render-cache-qa")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://road-render-cache-recovery.json")
	var plan:=Raster.plan_capture(Rect2(0,0,2048/.29,1113/.29),.29,2)
	check("desktop_2048_capture_covers_actual_pixels",not plan.is_empty() and plan.density>=.29 and plan.raster.x<=Raster.MAX_DIMENSION and plan.raster.y<=Raster.MAX_DIMENSION and int(plan.raster.x)*int(plan.raster.y)*2<=Raster.MAX_TEXELS,plan)
	check("typical_zoom_step_spare_density",not plan.is_empty() and plan.density>=.29*1.13,plan.get("density",0))
	check("huge_or_excess_layers_fall_back_live",Raster.plan_capture(Rect2(0,0,8192,8192),1.0,2).is_empty() and Raster.plan_capture(Rect2(0,0,2048,1113),1.0,7).is_empty())
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	for frame in 12:await process_frame
	var editor:Node=scene.native_world_editor
	check("actual_standalone_editor_opens",editor.active and editor.source_ready)
	check("opens_immutable_haven_as_separate_draft",editor.map_switcher.open_catalog(editor,"haven-reach.world.json"))
	check("source_draft_cancels_hidden_baked_tile_work",editor.render_tiles.pending.is_empty() and editor.render_tiles.tiles.is_empty() and not editor.render_tiles.is_processing())
	if not editor.map_switcher.custom:quit(1);return
	var deadline:=Time.get_ticks_msec()+30000
	while not editor.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	check("actual_native_lane_topology_ready",editor.traffic_preview.is_current())
	var g:Node=editor.gizmos
	var screen:=Vector2(1280,800)
	var world_center:=Vector2(1450,1000)*20.0
	view_at(g,world_center,screen,.012)
	var before:=counts(g)
	var whole:=records(g)
	check("whole_fit_has_every_exact_source_road",whole.size()==editor.authoring.doc.roads.size(),whole.size())
	view_at(g,world_center+Vector2(20000,14000),screen,.012)
	check("whole_map_pan_reuses_road_junction_alley_draw_commands",counts(g)==before and records(g).size()==whole.size(),[before,counts(g)])
	var close:=Vector2(775,960)*20.0
	view_at(g,close,screen,.11);before=counts(g)
	view_at(g,close,screen,.13)
	check("slab_seam_detail_threshold_invalidates_both_road_and_junction",counts(g).x>before.x and counts(g).y>before.y,[before,counts(g)])
	before=counts(g)
	view_at(g,close+Vector2(20,10)/.13,screen,.13)
	check("detail_small_pan_retains_padded_exact_art",counts(g)==before,[before,counts(g)])
	var road_plans:int=g.road_plan_rebuild_count
	view_at(g,close+Vector2(440,0)/.13,screen,.13)
	check("detail_pan_leaving_padding_rebuilds_all_visible_geometry",counts(g).x>before.x and counts(g).y>before.y and counts(g).z>before.z,[before,counts(g)])
	check("detail_pan_reuses_geometry_plan_without_recomputing_topology",g.road_plan_rebuild_count==road_plans,[road_plans,g.road_plan_rebuild_count])
	view_at(g,world_center,screen,.012)
	before=counts(g)
	g.layer_flags["road_isolation_layer"]=-1;g._prepare_static_road_paint()
	var isolated:=records(g)
	check("isolated_underworld_layer_rebuilds_legal_subset",counts(g).x>before.x and not isolated.is_empty() and isolated.size()<whole.size() and isolated.values().all(func(item):return Session.road_touches_layer(item.road,-1)),isolated.size())
	g.layer_flags["road_isolation_layer"]=99;g._prepare_static_road_paint()
	g.layer_flags["roads"]=false;g._prepare_static_road_paint()
	check("hiding_road_layer_removes_stale_group_draws",records(g).is_empty())
	g.layer_flags["roads"]=true;g._prepare_static_road_paint()
	check("restoring_road_layer_rebuilds_all_records",records(g).size()==whole.size(),records(g).size())
	var id:="road-67";var item:Dictionary=editor.authoring.road_at_id(id).duplicate(true)
	editor.source_id=id;editor.source_anchor=0;editor._refresh_authoring();g._prepare_static_road_paint()
	check("selected_road_retains_exact_live_centerline",bool(records(g).get(id,{}).get("focused",false)) and records(g)[id].line==g._draft_line(item,false))
	var old_line:PackedVector2Array=records(g)[id].line.duplicate()
	var point:=Vector2(item.points[0].x,item.points[0].y)+Vector2(2,3)
	before=counts(g)
	check("actual_road_anchor_edit_commits",editor.authoring.move_road_point(id,0,point,0),editor.authoring.last_error)
	editor._refresh_authoring();g._prepare_static_road_paint()
	check("actual_road_edit_invalidates_cached_geometry",counts(g).x>before.x and records(g)[id].line!=old_line and records(g)[id].line==g._draft_line(editor.authoring.road_at_id(id),false),[before,counts(g)])
	editor._undo();g._prepare_static_road_paint()
	check("undo_restores_exact_original_draw_path",editor.authoring.road_at_id(id)==item and records(g)[id].line==old_line)
	if DisplayServer.get_name()=="headless":
		check("headless_keeps_authoritative_live_sceneries",g.preview_scenery.visibility_layer!=0 and (not is_instance_valid(g.scenery_cache) or not g.scenery_cache.cache_ready))
	check("active_testing_manifest_byte_identical",sha==FileAccess.get_sha256(Pub.MANIFEST))
	print("NATIVE EDITOR ROAD RENDER CACHE: ","PASS" if failures==0 else "FAIL")
	editor.close_editor();scene.queue_free();await process_frame;quit(0 if failures==0 else 1)
