extends SceneTree
## Real catalog editor selection over the normal loaded Testing Map.
## The candidate remains an unactivated copied custom draft in QA user://.
const Publication=preload("res://scripts/world/world_publication.gd")
const NativeEditor=preload("res://scripts/dev/native_world_editor.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var pointer_sha:=FileAccess.get_sha256(Publication.MANIFEST)
	var active:=Publication.current()
	check("testing_map_stays_active",str(active.name)=="Testing Map" and str(active.id)!="haven-reach.world.json")
	check("candidate_in_read_only_bundled_catalog",Publication.catalog().any(func(row:Dictionary)->bool:return str(row.id)=="haven-reach.world.json"))
	if failures>0:quit(1);return
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/haven-catalog-qa-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://haven-catalog-recovery-%d.json"%Time.get_ticks_usec())
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for f in 15:await process_frame
	var world:Node=game.ground
	check("real_normal_play_uses_testing",game.published_game_world and str(world.data.editor_world_id)==str(active.id))
	var editor:Node=game.native_world_editor
	if not is_instance_valid(editor):
		editor=NativeEditor.new()
		editor.world=world;editor.player=game.vehicle;editor.driving_camera=get_first_node_in_group("player_camera")
		editor.traffic_network=world.get_node("AmbientTraffic").network
		game.add_child(editor)
	check("editor_passes_real_active_world_guard",editor.open_editor())
	if not editor.active:quit(1);return
	check("normal_editor_source_loaded",bool(editor.source_ready))
	editor.authoring.dirty=true
	check("dirty_active_edit_blocks_fresh_import",not editor.map_switcher.import_fresh_copy(editor,"haven-reach.world.json") and not editor.map_switcher.custom and editor.authoring.dirty)
	editor.authoring.dirty=false
	var selector:OptionButton=editor.map_switcher.selector
	var catalog_index: int=-1
	for i in selector.item_count:
		if str(selector.get_item_metadata(i))=="catalog:haven-reach.world.json":
			catalog_index=i
			break
	check("actual_map_selector_shows_haven_reach_bundled",catalog_index>=0 and selector.get_item_text(catalog_index)=="Haven Reach (bundled)")
	if catalog_index<0:quit(1);return
	selector.select(catalog_index)
	selector.item_selected.emit(catalog_index)
	check("catalog_open_selection",editor.map_switcher.custom)
	check("candidate_copied_to_independent_custom_draft",editor.map_switcher.custom and str(editor.map_switcher.current_file)=="haven-reach.world.json" and str(editor.authoring.doc.name)=="Haven Reach")
	if not editor.map_switcher.custom:quit(1);return
	var infill_ids:Dictionary={}
	for prop in editor.authoring.doc.props:
		if str(prop.id).begins_with("prop-city-infill-"):
			infill_ids[str(prop.id)]=true
	check("all_dense_city_buildings_individually_editable",infill_ids.size()>=125,infill_ids.size())
	var ids:Dictionary={}
	var signatures:Dictionary={}
	var valid:=true
	for i in range(editor.authoring.doc.roads.size()):
		var row:Dictionary=editor.authoring.doc.roads[i]
		if str(row.id)!="road-%d"%i or editor.authoring.source_road_id_for_runtime(i)!=str(row.id):valid=false
		ids[str(row.id)]=true
		var expected:=Session.road_path(row)
		var picked:PackedVector2Array=editor._source_road_path(row)
		var visual:PackedVector2Array=editor.gizmos._draft_line(row,false)
		if picked.size()!=expected.size() or visual.size()!=expected.size() or picked.size()<2:
			valid=false;continue
		for n in picked.size():
			if picked[n].distance_to(expected[n])>.002 or visual[n].distance_to(expected[n]*20)>.04:valid=false;break
		signatures[str(picked[0])+"|"+str(picked[-1])+"|"+str(picked.size())]=true
	var source_count:int=editor.authoring.doc.roads.size()
	check("all_distinct_native_editable_road_paths",valid and source_count>=61 and ids.size()==source_count and signatures.size()==source_count,signatures.size())
	# Actual editor calls request() when the custom map activates. Wait for
	# its own background lane-preview task instead of injecting a fake graph.
	var deadline:=Time.get_ticks_msec()+30000
	while not editor.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:
		editor.traffic_preview.poll()
		editor._update_traffic_preview()
		await process_frame
	editor._update_traffic_preview()
	check("real_async_native_traffic_preview_ready",editor.gizmos.network_is_draft and editor.traffic_preview.is_current())
	if editor.traffic_preview.is_current():
		var roads:Array=editor.traffic_preview.data.roads
		var graph:RefCounted=editor.gizmos.network
		var distinct:Dictionary={}
		for i in roads.size():distinct[int(roads[i].id)]=str(roads[i].name)
		check("draft_lane_network_preserves_distinct_source_ids",roads.size()==source_count and distinct.size()==source_count and graph.source_road_count==source_count,distinct.size())
		check("meaningful_lane_connector_topology",graph.connector_count>100 and graph.edges.size()>150,graph.connector_count)
		var grades:=0
		for road in roads:
			if road.has("elevation"):grades+=1
		check("draft_elevation_profiles_preserved",grades==6,grades)
		check("native_preview_has_underground_junctions",editor.gizmos.preview_junctions.any(func(j:Dictionary)->bool:return int(j.get("road_layer",0))==-1))
	# The old local draft deliberately differs from the latest bundled source.
	var old_file: String=editor.map_switcher.current_file
	editor.authoring.doc.name="Haven Reach — personal edits"
	editor.authoring.dirty=true
	check("save_personal_haven_revision",editor.map_switcher.save_current(editor))
	var old_path:=Library.folder().path_join(old_file)
	var old_sha:=FileAccess.get_sha256(old_path)
	var bundled:Dictionary={}
	for row in Publication.catalog():
		if str(row.id)=="haven-reach.world.json":bundled=JSON.parse_string(FileAccess.get_file_as_string(str(row.source)))
	check("fresh_copy_action_exists_in_map_menu",is_instance_valid(editor.map_menu) and editor.map_menu.get_popup().get_item_index(1)>=0)
	editor.map_menu.get_popup().id_pressed.emit(1)
	check("fresh_copy_dialog_visible",editor.map_switcher.fresh_copy_dialog.visible)
	var choices:OptionButton=editor.map_switcher.fresh_copy_choices
	for i in choices.item_count:
		if str(choices.get_item_metadata(i))=="haven-reach.world.json":choices.select(i);break
	editor.map_switcher.fresh_copy_dialog.confirmed.emit()
	var fresh_file:String=editor.map_switcher.current_file
	var fresh_doc:=Library.load_map(fresh_file)
	check("fresh_copy_has_independent_identity",fresh_file!=old_file and fresh_file.begins_with("haven-reach-copy-") and str(fresh_doc.name).contains("fresh copy"))
	var expected:Dictionary=bundled.duplicate(true)
	expected.name=fresh_doc.get("name","")
	check("fresh_copy_preserves_all_bundled_source_content",fresh_doc==expected and editor.authoring.doc==expected)
	check("old_draft_bytes_are_unchanged",FileAccess.get_sha256(old_path)==old_sha)
	editor.authoring.doc.name="Haven Fresh edit"
	editor.authoring.dirty=true
	check("fresh_copy_can_save_independently",editor.map_switcher.save_current(editor,true) and Library.load_map(fresh_file).name=="Haven Fresh edit" and FileAccess.get_sha256(old_path)==old_sha)
	check("both_copies_in_library",Library.list_maps().size()==2)
	editor.authoring.doc.name="Haven Fresh unsaved"
	editor.authoring.dirty=true
	check("second_import_saves_dirty_custom_to_its_own_file",editor.map_switcher.import_fresh_copy(editor,"haven-reach.world.json") and Library.load_map(fresh_file).name=="Haven Fresh unsaved")
	check("repeated_import_is_unique_and_preserves_original",editor.map_switcher.current_file!=fresh_file and editor.map_switcher.current_file!=old_file and Library.list_maps().size()==3 and FileAccess.get_sha256(old_path)==old_sha)
	check("testing_pointer_still_identical",FileAccess.get_sha256(Publication.MANIFEST)==pointer_sha and str(Publication.current().id)==str(active.id))
	editor.close_editor()
	print("HAVEN REACH CATALOG EDITOR: %s"%["PASS" if failures==0 else "FAIL (%d)"%failures])
	quit(0 if failures==0 else 1)
