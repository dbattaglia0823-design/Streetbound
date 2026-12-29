extends SceneTree
const Library=preload("res://scripts/dev/native_map_library.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func selector_has_exact_maps(switcher, custom_files: Array[String]) -> bool:
	# One loaded world, every other immutable bundled world, and exactly the
	# isolated author's saved maps. The publication catalog can grow without
	# silently dropping entries or letting duplicate/stale rows pass.
	var expected: Array[String]=[""]
	for map in Publication.catalog():
		if str(map.archive)!=str(switcher.loaded_archive):
			expected.append(("catalog-copy:" if str(map.archive)==Publication.DEFAULT_ARCHIVE else "catalog:")+str(map.id))
	expected.append_array(custom_files)
	var actual: Array[String]=[]
	for i in switcher.selector.item_count:
		actual.append(str(switcher.selector.get_item_metadata(i)))
	expected.sort()
	actual.sort()
	if actual!=expected:
		print("Expected map metadata ",expected,"; actual ",actual)
	return actual==expected
func run() -> void:
	var folder="res://.runtime/map-library-test-%d"%Time.get_ticks_usec()
	OS.set_environment("STREETBOUND_MAP_LIBRARY",folder)
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH",folder+"/draft.json")
	var map_hash:=FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")
	var scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	for i in 6:await process_frame
	var e=scene.native_world_editor;var original=e.authoring;var switcher=e.map_switcher
	check("publish_controls_exist_and_active_default_is_safe",
		is_instance_valid(switcher.publish_button) and
		switcher.publish_button.disabled and switcher.restore_button.disabled==(str(Publication.current().archive)==Publication.DEFAULT_ARCHIVE) and
		is_instance_valid(switcher.publication_status))
	var active:=Publication.current()
	var bundled:=Publication.default_world()
	check("play_and_bundled_labels_show_actual_race_counts",switcher.selector.get_item_text(0).contains("PLAY snapshot, "+switcher.race_count_text(switcher.loaded_race_count)) and switcher.publication_status.text.contains(switcher.publication_label(active)) and switcher.restore_button.text.contains("Bundled Testing Map ("+switcher.race_count_text(switcher.publication_race_count(bundled))+")"))
	if str(active.archive)!=str(bundled.archive):
		switcher._show_restore(e)
		check("restore_confirmation_distinguishes_current_and_baseline",switcher.restore_dialog.visible and switcher.restore_dialog.dialog_text.contains("Current PLAY: "+switcher.publication_label(active)) and switcher.restore_dialog.dialog_text.contains("Replace with: "+switcher.publication_label(bundled)))
		switcher.restore_dialog.hide()
	switcher.show_create(e)
	check("new_map_opens_size_dialog",switcher.dialog.visible and switcher.width.min_value==600 and switcher.width.max_value==24000)
	switcher.map_name.text="Lake district";switcher.width.value=1200;switcher.height.value=900;switcher.create_map(e);switcher.dialog.hide()
	check("new_map_is_blank_and_correctly_sized",switcher.custom and e.authoring.doc.world.width==1200 and e.authoring.doc.world.height==900 and e.authoring.doc.roads.is_empty() and e.authoring.doc.regions.is_empty() and e.world.data.props.is_empty())
	check("custom_map_publisher_unlocked_in_builder",not switcher.publish_button.disabled)
	check("map_weather_control_stays_out_of_fixed_header",
		is_instance_valid(switcher.weather_option) and
		e.settings_panel.is_ancestor_of(switcher.weather_option) and
		not switcher.weather_option.disabled)
	switcher._change_weather(e,2)
	check("map_weather_is_authored_and_undoable",
		is_equal_approx(float(e.authoring.doc.get("rain_intensity",0.0)),0.65) and
		e.authoring.dirty)
	switcher._show_publish(e)
	check("publishing_requires_explicit_confirmation",switcher.publish_dialog.visible and
		switcher.publish_dialog.dialog_text.contains("Player Spawn"))
	switcher.publish_dialog.hide()
	var first: String=switcher.current_file
	var Session=preload("res://scripts/dev/native_map_edit_session.gd")
	var Switcher=preload("res://scripts/dev/native_map_switcher.gd")
	var lake_points: Array[Vector2]=[Vector2.ZERO,Vector2(1200,0),Vector2(1200,900),Vector2(0,900)]
	var island_points: Array[Vector2]=[Vector2(450,300),Vector2(650,300),Vector2(650,500),Vector2(450,500)]
	var lake: String=e.authoring.add_region(lake_points,"lake")
	var island: String=e.authoring.add_region(island_points,"forest")
	e._refresh_authoring()
	check("terrain_can_cover_every_map_edge",not lake.is_empty() and not island.is_empty())
	check("islands_draw_over_water_in_authored_order",switcher.terrain.get_child_count()==3 and switcher.terrain.get_child(1).material.shader==preload("res://scripts/dev/custom_water.gdshader") and switcher.terrain.get_child(2).material.shader==preload("res://scripts/world/mountain_ground.gdshader"))
	check("terrain_can_resize_past_map_edges",e.authoring.resize_region(lake,1.5,1.5) and float(e.authoring.doc.regions[0].points[0].x)<0.0)
	check("terrain_overhang_undo",e.authoring.undo() and is_zero_approx(float(e.authoring.doc.regions[0].points[0].x)))
	check("terrain_overhang_redo",e.authoring.redo() and float(e.authoring.doc.regions[0].points[0].x)<0.0)
	check("terrain_can_move_beyond_map",e.authoring.move_shape("regions",lake,Vector2(-300,0)))
	check("terrain_move_undo",e.authoring.undo())
	check("oversized_terrain_save_round_trip",switcher.save_current(e) and float(Library.load_map(switcher.current_file).regions[0].points[0].x)<0.0)
	check("terrain_overhang_still_rejects_extreme_coordinates",not e.authoring.resize_region(lake,1000,1000))
	check("terrain_overhang_does_not_allow_outside_markers",e.authoring.add_marker(Vector2(-10,50),"custom").is_empty())
	e._refresh_authoring()
	check("new_terrain_has_no_legacy_relief_texture",switcher.terrain.land_material.get_shader_parameter("relief").get_image().get_pixel(0,0).a==0)
	var depth_field: Dictionary=switcher.terrain.shore_field(lake_points.map(func(p):return {"x":p.x,"y":p.y}),[])
	var distance: Image=depth_field.texture.get_image()
	check("water_depth_is_continuous_and_shallow_near_shore",distance.get_pixel(0,0).r==0 and distance.get_pixel(distance.get_width()/2,distance.get_height()/2).r>distance.get_pixel(4,4).r)
	check("custom_map_save_is_successful",switcher.save_current(e) and not e.authoring.dirty)
	check("saved_map_keeps_weather_preset",
		is_equal_approx(float(Library.load_map(switcher.current_file).get("rain_intensity",0.0)),0.65))
	check("saved_map_can_be_overwritten_atomically",switcher.save_current(e) and Library.load_map(first).regions.size()==2)
	switcher.map_name.text="Desert loop";switcher.width.value=800;switcher.height.value=800;switcher.create_map(e)
	var second: String=switcher.current_file
	check("multiple_maps_appear_in_dropdown",first!=second and selector_has_exact_maps(switcher,[first,second]) and Library.list_maps().size()==2)
	check("draft_journals_do_not_appear_as_saved_maps",Library.list_maps().all(func(p):return not p.file.contains(".draft")))
	for i in switcher.selector.item_count:
		if str(switcher.selector.get_item_metadata(i))==first:switcher.select(e,i);break
	print("RESTORED MAP ",e.authoring.doc.name," ",e.world.data.size," regions ",e.authoring.doc.regions.size())
	check("switching_maps_restores_saved_terrain_and_size",e.authoring.doc.name=="Lake district" and e.authoring.doc.regions.size()==2 and Vector2(e.world.data.size[0],e.world.data.size[1])==Vector2(1200,900))
	check("switching_maps_restores_weather_control",
		is_equal_approx(float(e.authoring.doc.get("rain_intensity",0.0)),0.65) and
		switcher.weather_option.selected==2)
	# Reproduce a legacy out-of-bounds tunnel saved before stricter validation.
	var valid_doc: Dictionary=Library.load_map(first)
	var invalid_doc:=valid_doc.duplicate(true)
	var road: Dictionary={"id":"road-1","name":"Edge tunnel","roadClass":"city","surface":"asphalt","width":10.0,"lanes":2,"shoulder":2.0,"smooth":true,"markings":true,"points":[{"x":1170.0,"y":300.0},{"x":1245.0,"y":300.0},{"x":1290.0,"y":300.0},{"x":1365.0,"y":300.0}],"elevation":{"start_layer":0,"end_layer":0,"point_layers":[0,-1,-1,0]}}
	invalid_doc.roads.append(road)
	check("outside_tunnel_rejected_by_normal_validation",not Session.new()._valid_source(invalid_doc))
	var recovery_file: String=Library.folder().path_join("edge-recovery-fixture.world.json")
	var stream:=FileAccess.open(recovery_file,FileAccess.WRITE)
	stream.store_string(JSON.stringify(invalid_doc));stream.close()
	var before_sha:=FileAccess.get_sha256(recovery_file)
	var recovery: Dictionary=Switcher.recover_source("edge-recovery-fixture.world.json")
	check("edge_tunnel_recovery_keeps_other_entities_and_original_bytes",not recovery.doc.is_empty() and Session.new()._valid_source(recovery.doc) and recovery.doc.regions==invalid_doc.regions and FileAccess.get_sha256(recovery_file)==before_sha and not str(recovery.message).is_empty())
	if not recovery.doc.is_empty():
		var recovered_road: Dictionary=recovery.doc.roads[-1]
		check("recovered_tunnel_ends_underground_at_boundary",float(recovered_road.points[-1].x)==1200.0 and int(recovered_road.elevation.end_layer)==-1 and float(recovered_road.points[0].x)<=1149.9+.001)
		var reverse: Dictionary=road.duplicate(true)
		reverse.points.reverse()
		var reverse_fix: Dictionary=Session.edge_tunnel_profile(reverse,Vector2(1200,900),true)
		check("edge_recovery_preserves_reversed_direction",reverse_fix.has("road") and int(reverse_fix.road.elevation.start_layer)==-1 and float(reverse_fix.road.points[0].x)==1200.0)
	var normal: Dictionary=road.duplicate(true)
	normal.erase("elevation")
	normal.points=[{"x":1100.0,"y":200.0},{"x":1200.0,"y":200.0}]
	var edge: Dictionary=Session.edge_tunnel_profile(normal,Vector2(1200,900))
	check("new_edge_tunnel_uses_one_approach",edge.has("road") and int(edge.road.elevation.end_layer)==-1 and Session.new()._valid_source({"format":"gdt.racing-world","version":2,"customMap":true,"name":"Edge","world":{"width":1200,"height":900,"base":"grass"},"roads":[edge.road],"regions":[],"props":[],"markers":[],"assets":[]}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(recovery_file))
	check("saved_custom_terrain_can_be_deleted",e.authoring.delete_entity(lake))
	e._undo();check("terrain_deletion_supports_undo",e.authoring.doc.regions.size()==2)
	switcher.select(e,0)
	check("active_world_returns_without_modification",not switcher.custom and e.authoring==original and not e.world.data.roads.is_empty() and FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")==map_hash)
	check("publish_disables_when_no_custom_map_is_selected",switcher.publish_button.disabled)
	check("active_delete_disabled",switcher.delete_button.disabled)
	check("protected_and_traversal_rejected",not Library.trash_map(first,first,FileAccess.get_sha256(Library.folder().path_join(first))).ok and not Library.trash_map("../escape.world.json","","invalid").ok)
	check("stale_delete_rejected",not Library.trash_map(first,"","stale").ok and not Library.load_map(first).is_empty())
	for i in switcher.selector.item_count:
		if str(switcher.selector.get_item_metadata(i))==first:switcher.select(e,i);break
	check("custom_delete_enabled",not switcher.delete_button.disabled)
	switcher._show_delete(e)
	check("delete_requires_confirmation",switcher.delete_dialog.visible and not Library.load_map(first).is_empty())
	switcher.delete_dialog.hide()
	check("cancel_keeps_map",not Library.load_map(first).is_empty())
	switcher._change_weather(e,3)
	switcher._show_delete(e)
	switcher._delete_current(e);switcher.delete_dialog.hide()
	check("delete_returns_to_active_world_and_refreshes_list",not switcher.custom and selector_has_exact_maps(switcher,[second]) and Library.list_maps().size()==1 and Library.load_map(first).is_empty() and not Library.load_map(second).is_empty())
	var trash:=DirAccess.open(Library.folder().path_join("deleted-maps"))
	var recovered: Dictionary={}
	if trash!=null:
		for name in trash.get_directories():
			var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(Library.folder().path_join("deleted-maps").path_join(name).path_join(first)))
			if parsed is Dictionary:recovered=parsed
	check("deleted_map_preserves_latest_edits",recovered.get("name","")=="Lake district" and is_equal_approx(float(recovered.get("rain_intensity",0)),1.0))
	check("delete_leaves_other_map_and_stock_world",Library.list_maps().size()==1 and FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")==map_hash)
	for i in 5:await process_frame
	check("new_header_does_not_overlap_toolbar",e.root_ui.get_node("BuilderHeader").get_rect().end.y<=e.root_ui.get_node("BuilderTools").position.y)
	e._discard_draft();scene.queue_free();await process_frame;await process_frame
	print("MAP LIBRARY: ","PASS" if failures.is_empty() else str(failures));quit(0 if failures.is_empty() else 1)
