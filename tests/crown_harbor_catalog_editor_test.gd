extends SceneTree
## Native editor, immutable catalog and fresh-copy isolation on actual content.
const Publication=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Parking=preload("res://scripts/dev/native_parking_review.gd")
const MapId="crown-harbor.world.json"
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)]);if not ok:failures+=1
	return ok
func poll(predicate:Callable,seconds:int=90)->bool:
	var deadline:=Time.get_ticks_msec()+seconds*1000
	while Time.get_ticks_msec()<deadline:
		if predicate.call():return true
		await process_frame
	return predicate.call()
func finish()->void:
	print("CROWN HARBOR CATALOG EDITOR: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var pointer:=FileAccess.get_sha256(Publication.MANIFEST)
	var active:=Publication.current()
	var catalog:Dictionary={};var prior:Dictionary={}
	for row in Publication.catalog():
		catalog[str(row.id)]=row
		for path in [str(row.source),str(row.archive)]:prior[path]=FileAccess.get_sha256(path)
	if not check("three_distinct_catalog_maps_and_testing_still_active",catalog.size()==3 and catalog.has(MapId) and catalog.has("haven-reach.world.json") and str(active.name)=="Testing Map",catalog.keys()):finish();return
	var entry:Dictionary=catalog[MapId]
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(entry.source)))
	check("immutable_snapshot_matches_editable_source",FileAccess.get_sha256(str(entry.source))==FileAccess.get_sha256("res://map-editor/maps/crown-harbor.world.json"))
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/crown-catalog-qa-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://crown-catalog-recovery-%d.json"%Time.get_ticks_usec())
	change_scene_to_file("res://scenes/world_editor.tscn")
	if not check("real_standalone_editor_opens_testing",await poll(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.active)):finish();return
	var editor:Node=current_scene.native_world_editor
	check("testing_editor_source_ready",editor.source_ready and not editor.map_switcher.custom)
	editor.authoring.dirty=true
	check("dirty_testing_draft_blocks_crown_import",not editor.map_switcher.import_fresh_copy(editor,MapId) and not editor.map_switcher.custom and editor.authoring.dirty)
	editor.authoring.dirty=false
	var selector:OptionButton=editor.map_switcher.selector;var index:=-1
	for i in selector.item_count:
		if str(selector.get_item_metadata(i))=="catalog:"+MapId:index=i;break
	if not check("actual_crown_harbor_selector_entry",index>=0 and selector.get_item_text(index)=="Crown Harbor (bundled)"):finish();return
	selector.select(index);selector.item_selected.emit(index)
	if not check("catalog_selection_copies_all_source_content",await poll(func():return editor.map_switcher.custom and editor.map_switcher.current_file==MapId) and editor.authoring.doc==source):finish();return
	# Every authored road remains independently pickable and exactly follows
	# the source path, including curved/elevated sections, not a raster mask.
	var ids:Dictionary={};var signatures:Dictionary={};var valid:=true
	for i in source.roads.size():
		var row:Dictionary=editor.authoring.doc.roads[i]
		var expected:=Session.road_path(row)
		var picked:PackedVector2Array=editor._source_road_path(row)
		var visual:PackedVector2Array=editor.gizmos._draft_line(row,false)
		if str(row.id)!="road-%d"%i or editor.authoring.source_road_id_for_runtime(i)!=str(row.id):valid=false
		ids[str(row.id)]=true
		if picked.size()!=expected.size() or visual.size()!=expected.size() or picked.size()<2:valid=false;continue
		for n in picked.size():
			if picked[n].distance_to(expected[n])>.002 or visual[n].distance_to(expected[n]*20)>.04:valid=false;break
		signatures[str(picked[0])+"|"+str(picked[-1])+"|"+str(picked.size())]=true
	check("native_editor_every_road_is_distinct_and_exact",valid and ids.size()==source.roads.size() and signatures.size()==source.roads.size(),ids.size())
	check("actual_async_draft_lane_preview_ready",await poll(func():return editor.traffic_preview.is_current()) and editor.gizmos.network_is_draft)
	if editor.traffic_preview.is_current():
		var graph:RefCounted=editor.gizmos.network
		check("live_draft_lane_graph_tracks_all_native_source_roads",graph.source_road_count==source.roads.size() and graph.edges.size()>source.roads.size()*2,[graph.source_road_count,graph.edges.size(),graph.connector_count])
	# Exercise actual source parking and render instances before and after a real
	# road point edit. Reference is the unchanged exhaustive scan and full
	# narrow-phase throat and stall layout, not merely candidate counts.
	var old_doc:Dictionary=editor.authoring.doc.duplicate(true)
	for pass_no in 2:
		if pass_no==1:
			var road:Dictionary=editor.authoring.doc.roads[0]
			var pt:=Vector2(road.points[1].x,road.points[1].y)
			check("actual_road_anchor_commit",editor.authoring.move_road_point(str(road.id),1,pt+Vector2(4,4),0.0))
			editor._refresh_authoring()
		var paths:=Parking.road_paths(editor.authoring.doc.roads)
		var solids:=Parking.solid_index(editor.authoring.doc.props)
		var exact:=0;var total:=0
		for prop in editor.authoring.doc.props:
			if str(prop.type)!="parking":continue
			total+=1
			var lot:=Parking.lot_instance(prop)
			var expected_review:=Parking.review(lot,paths,editor.authoring.doc.props)
			var actual_review:=Parking.review(lot,paths,editor.authoring.doc.props,solids)
			var rendered:Dictionary=editor.gizmos.preview_scenery.prop_list[editor.gizmos.preview_indices[str(prop.id)]]
			if expected_review==actual_review and rendered.get("road_access",{})==expected_review.get("access",{}) and rendered.get("stall_blockers",[])==(expected_review.stall_blockers if expected_review.has("stall_blockers") else Parking.source_solids(lot,editor.authoring.doc.props)):exact+=1
		check("all_crown_parking_exact_exhaustive_and_rendered_pass_%d"%pass_no,total>=120 and exact==total,[exact,total])
	editor._undo()
	check("road_undo_exact_source_and_clean",editor.authoring.doc==old_doc and not editor.authoring.dirty)
	# A rotated object spanning a cell edge, long wide obstacle, off-layer
	# guardrail and explicit nonsolid placement exercise conservative bounds.
	var blockers:Array=[
		{"type":"building","x":63.99,"y":128.0,"rotation":48.0,"assetSize":[25.0,40.0],"scale":1.0},
		{"type":"warehouse","x":256.0,"y":128.0,"rotation":33.0,"assetSize":[2000.0,300.0],"scale":1.0},
		{"type":"guardrail","x":64.1,"y":128.0,"rotation":0.0,"assetSize":[80.0,1.0],"guardrailLayers":[1]},
		{"type":"building","x":64.0,"y":128.0,"rotation":30.0,"assetSize":[12.0,12.0],"collisionEnabled":false},
		{"type":"barrier","x":128.1,"y":64.0,"rotation":45.0,"assetSize":[75.0,4.0]}]
	var test_lot:Dictionary={"p":[64.0,128.0],"size":[30.0,30.0],"angle":.4}
	var expected_solids:=Parking.source_solids(test_lot,blockers)
	check("parking_index_cell_edges_wide_rotated_exact",expected_solids.size()>=2 and expected_solids==Parking.source_solids(test_lot,blockers,Parking.solid_index(blockers)))
	var capture_dir:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not capture_dir.is_empty() and DisplayServer.get_name()!="headless":
		editor._fit_map()
		for i in 18:await process_frame
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		check("actual_full_editor_map_capture",not shot.is_empty() and shot.save_png(capture_dir.path_join("00_full_native_editor.png"))==OK,shot.get_size())
	var personal:String=editor.map_switcher.current_file
	editor.authoring.doc.name="Crown Harbor — local edits";editor.authoring.dirty=true
	check("save_personal_revision",editor.map_switcher.save_current(editor))
	var saved:=Library.folder().path_join(personal);var saved_sha:=FileAccess.get_sha256(saved)
	editor.map_switcher.fresh_copy_button.pressed.emit()
	var dialog:ConfirmationDialog=editor.map_switcher.fresh_copy_dialog
	check("real_fresh_copy_dialog_present",is_instance_valid(dialog) and dialog.visible)
	var choices:OptionButton=editor.map_switcher.fresh_copy_choices
	for i in choices.item_count:
		if str(choices.get_item_metadata(i))==MapId:choices.select(i);break
	dialog.confirmed.emit()
	if not check("fresh_copy_is_separate_editable_identity",await poll(func():return str(editor.map_switcher.current_file).begins_with("crown-harbor-copy-"))):finish();return
	var fresh_file:String=editor.map_switcher.current_file
	var fresh_doc:=Library.load_map(fresh_file);var expected:Dictionary=source.duplicate(true);expected.name=fresh_doc.get("name","")
	check("fresh_copy_content_matches_current_immutable_source",fresh_doc==expected and editor.authoring.doc==expected)
	check("prior_personal_draft_bytes_unchanged",FileAccess.get_sha256(saved)==saved_sha)
	editor.authoring.doc.name="Crown Harbor — independent second edit";editor.authoring.dirty=true
	check("both_local_copies_can_save_independently",editor.map_switcher.save_current(editor,true) and Library.load_map(fresh_file).name=="Crown Harbor — independent second edit" and FileAccess.get_sha256(saved)==saved_sha and Library.list_maps().size()==2)
	check("testing_pointer_and_every_immutable_catalog_source_archive_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==pointer and prior.keys().all(func(path):return FileAccess.get_sha256(path)==prior[path]))
	finish()
