extends SceneTree
## Actual native editor on Testing and the published Haven custom copy.
## Assert source/undo/recovery and unchanged preview identity across edits.
const Pub=preload("res://scripts/world/world_publication.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Parking=preload("res://scripts/dev/native_parking_review.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,d:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,d]);if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func at(prop:Dictionary)->Vector2:return Vector2(float(prop.x),float(prop.y))
func instance_for(g,id:String)->Dictionary:return g.preview_scenery.prop_list[int(g.preview_indices[id])]
func one_shape(g,id:String)->CollisionShape2D:
	var shapes:Array=g._collision_shapes.get(id,[])
	return shapes[0] if shapes.size()==1 else null
func fitted(g,prop:Dictionary)->Rect2:
	return Fit.collision_rect(g._prop_texture(prop),g._prop_size(prop),str(prop.type),str(prop.get("assetPath","")))
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):printerr("FAIL isolation");quit(1);return
	var published_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://incremental-qa-maps")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://incremental-testing-recovery.json")
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);await frames(12)
	var e:Node=scene.native_world_editor;var g:Node=e.gizmos
	check("actual_testing_native_editor_open",e.active and e.source_ready and not e.map_switcher.custom)
	var legacy:Dictionary={}
	for prop in e.authoring.doc.props:
		if str(prop.type) in ["house","building"] and not bool(prop.get("hidden",false)):
			legacy=prop.duplicate(true);break
	if not legacy.is_empty():
		var id:=str(legacy.id);e.source_id=id;e._refresh_authoring()
		var prior_rev:int=e.authoring.edit_revision;var prior_count:int=e.authoring.history.size()
		check("legacy_composed_move_keeps_one_undo_snapshot",e.authoring.edit_entity(id,{"rotation":float(legacy.rotation)},at(legacy)+Vector2(8,2)) and e.authoring.history.size()==prior_count+1 and e.authoring.edit_revision==prior_rev+1)
		e._refresh_authoring()
		check("legacy_modified_source_has_live_art_and_collision",g.preview_indices.has(id) and is_instance_valid(one_shape(g,id)) and at(e.authoring.prop_at_id(id)).distance_to(at(legacy)+Vector2(8,2))<.001)
		e._undo()
		check("legacy_undo_restores_exact_source_record",e.authoring.prop_at_id(id)==legacy and not g.preview_indices.has(id))
	else:check("legacy_authored_house_fixture",false)
	check("open_actual_haven_custom_copy",e.map_switcher.open_catalog(e,"haven-reach.world.json"))
	await frames(15)
	check("dense_source_count",e.authoring.doc.props.size()>4000,e.authoring.doc.props.size())
	var first:Dictionary={};var second:Dictionary={}
	for prop in e.authoring.doc.props:
		if not str(prop.get("assetPath","")).contains("ConnectedBuilding") or not is_instance_valid(one_shape(g,str(prop.id))):continue
		if first.is_empty() and fitted(g,prop).get_center().length()>.01:first=prop.duplicate(true)
		elif not first.is_empty() and at(prop).distance_to(at(first))>20:second=prop.duplicate(true);break
	if not check("two_real_asymmetric_fitted_native_buildings",not first.is_empty() and not second.is_empty()):quit(1);return
	var id:=str(first.id);var neighbor_id:=str(second.id)
	var origin:=at(first)*20.0;var before_rev:int=e.authoring.edit_revision;var before_history:int=e.authoring.history.size()
	var before_fp:String=e.authoring._fingerprint(e.authoring.doc)
	var rows_before:int=e.entity_list_rebuild_count
	var normalized:=JSON.stringify(JSON.parse_string(JSON.stringify(e.authoring.doc))).sha256_text()
	check("normalized_fingerprint_stays_exact",before_fp==normalized)
	# Exact serialized bytes must be the cache identity, even when a caller
	# changes the same Dictionary object or different numeric token types.
	var scratch:=Session.new()
	var sample:Dictionary={"value":1,"list":[2,3.0]}
	for i in 20:
		sample.value=i
		var expected:=JSON.stringify(JSON.parse_string(JSON.stringify(sample))).sha256_text()
		check("fingerprint_exact_mutation_%d"%i,scratch._fingerprint(sample)==expected)
	check("fingerprint_cache_bounded_and_eviction_safe",scratch._fingerprint_cache.size()<=scratch.FINGERPRINT_CACHE_LIMIT and scratch._fingerprint({"value":1,"list":[2,3.0]})==JSON.stringify(JSON.parse_string(JSON.stringify({"value":1,"list":[2,3.0]}))).sha256_text())
	check("same_composed_values_are_noop",e.authoring.edit_entity(id,{"rotation":first.rotation},at(first)) and e.authoring.edit_revision==before_rev and e.authoring.history.size()==before_history and e.authoring._fingerprint(e.authoring.doc)==before_fp)
	var original_shape:CollisionShape2D=one_shape(g,id)
	var independent_shape:CollisionShape2D=one_shape(g,neighbor_id)
	var neighbor_identity:int=independent_shape.get_instance_id()
	var shape_identity:int=original_shape.get_instance_id()
	var rectangle:=fitted(g,first)
	var source_angle:=deg_to_rad(float(first.rotation))
	var original_center:=origin+rectangle.get_center().rotated(source_angle)
	check("source_fitted_shape_exact",original_shape.position.distance_to(original_center)<.01 and original_shape.shape.size.distance_to(rectangle.size)<.01)
	var old_art_count:int=g.scenery_instances_rebuilt;var old_shape_count:int=g.collision_shapes_rebuilt
	var old_scenery_count:int=g.scenery_rebuild_count
	e.source_id=id;e.source_anchor=-1
	e.pending_drag={"kind":"prop","id":id,"from":origin,"grab":origin,"to":origin}
	e._refresh_authoring()
	check("press_does_not_rebuild_4005_art_or_colliders",g.scenery_instances_rebuilt==old_art_count and g.collision_shapes_rebuilt==old_shape_count and g.scenery_rebuild_count==old_scenery_count)
	var moved_to:=origin+Vector2(120,80)
	var rotated:=float(first.rotation)+15.0
	e.pending_drag.to=moved_to;e.pending_drag.rotation=rotated;g.update_prop_drag(e.pending_drag)
	var fixed:Dictionary=instance_for(g,id)
	var moving:Dictionary=g.drag_scenery.prop_list[0]
	check("static_ink_remains_source_exact_moving_ink_is_independent",Vector2(fixed.p[0],fixed.p[1])*20==origin and Vector2(moving.p[0],moving.p[1])*20==moved_to and absf(float(moving.angle)-deg_to_rad(rotated))<.001 and g.preview_scenery.suppressed_preview_id==id)
	check("drag_moves_same_fitted_shape_with_exact_rotated_offset",one_shape(g,id).get_instance_id()==shape_identity and original_shape.position.distance_to(moved_to+rectangle.get_center().rotated(deg_to_rad(rotated)))<.01 and absf(original_shape.rotation-deg_to_rad(rotated))<.001 and original_shape.shape.size.distance_to(rectangle.size)<.01)
	check("neighbor_collision_identity_unchanged_during_drag",one_shape(g,neighbor_id).get_instance_id()==neighbor_identity)
	e._cancel_gesture()
	check("cancel_restores_same_original_shape_and_art",e.pending_drag.is_empty() and g.drag_scenery.prop_list.is_empty() and g.preview_scenery.suppressed_preview_id.is_empty() and one_shape(g,id).get_instance_id()==shape_identity and original_shape.position.distance_to(original_center)<.01 and e.authoring.prop_at_id(id)==first and e.authoring.history.size()==before_history and e.authoring.edit_revision==before_rev)
	var new_at:=at(first)+Vector2(6,4)
	check("actual_composed_move_rotate_commits",e.authoring.edit_entity(id,{"rotation":rotated},new_at));e._refresh_authoring()
	check("pose_edit_retains_entity_presentation_rows",e.entity_list_rebuild_count==rows_before and str(e.entity_list.get_item_metadata(e._entity_indices[id]))==id)
	var moved:Dictionary=e.authoring.prop_at_id(id)
	var new_shape:CollisionShape2D=one_shape(g,id)
	check("single_actual_commit_revision_history_dirty",e.authoring.edit_revision==before_rev+1 and e.authoring.history.size()==before_history+1 and e.authoring.dirty and at(moved)==new_at and float(moved.rotation)==rotated)
	check("only_single_changed_prop_and_collider_rebuilt",g.scenery_instances_rebuilt==old_art_count+1 and g.collision_shapes_rebuilt==old_shape_count+1 and one_shape(g,neighbor_id).get_instance_id()==neighbor_identity,[g.scenery_instances_rebuilt-old_art_count,g.collision_shapes_rebuilt-old_shape_count])
	check("new_committed_art_and_fitted_shape_match",Vector2(instance_for(g,id).p[0],instance_for(g,id).p[1])==new_at and new_shape.position.distance_to(new_at*20.0+rectangle.get_center().rotated(deg_to_rad(rotated)))<.01 and absf(new_shape.rotation-deg_to_rad(rotated))<.001 and new_shape.shape.size.distance_to(rectangle.size)<.01)
	var journal:=Library.folder().path_join(e.map_switcher.current_file+".draft.json")
	var recovered:Variant=JSON.parse_string(FileAccess.get_file_as_string(journal))
	check("recovery_journal_keeps_exact_full_current_source",recovered is Dictionary and e.authoring._fingerprint(recovered)==e.authoring._fingerprint(e.authoring.doc))
	e._undo()
	check("undo_returns_exact_fingerprint_clean_and_removes_recovery",e.authoring._fingerprint(e.authoring.doc)==before_fp and e.authoring.prop_at_id(id)==first and not e.authoring.dirty and not FileAccess.file_exists(journal))
	e._redo()
	check("redo_restores_exact_record_recovery_and_neighbor_shape",e.authoring.prop_at_id(id)==moved and e.authoring.dirty and FileAccess.file_exists(journal) and one_shape(g,neighbor_id).get_instance_id()==neighbor_identity)
	e._undo()
	var renamed:=str(first.get("name",id))+" QA"
	check("rename_edit_changes_entity_presentation",e.authoring.edit_entity(id,{"name":renamed},at(first)))
	e._refresh_authoring()
	check("rename_updates_existing_identity_and_list_label",e.entity_list_rebuild_count>rows_before and e.entity_list.get_item_text(e._entity_indices[id]).begins_with(renamed))
	e._undo()
	check("rename_undo_recovers_exact_label",e.authoring.prop_at_id(id)==first and not e.entity_list.get_item_text(e._entity_indices[id]).begins_with(renamed))
	var saved_revision:int=e.authoring.edit_revision;var saved_history:int=e.authoring.history.size()
	check("invalid_out_of_bounds_composed_edit_still_rejected",not e.authoring.edit_entity(id,{"rotation":rotated},Vector2(-10000,-10000)) and e.authoring.edit_revision==saved_revision and e.authoring.history.size()==saved_history and e.authoring.prop_at_id(id)==first)
	var bounded:Array[Dictionary]=Parking.road_paths(e.authoring.doc.roads)
	var exhaustive:Array[Dictionary]=[]
	for road in bounded:
		var record:Dictionary=road.duplicate();record.erase("bounds");exhaustive.append(record)
	var total:=0;var exact:=0
	var solids:=Parking.solid_index(e.authoring.doc.props)
	for prop in e.authoring.doc.props:
		if str(prop.type)!="parking":continue
		total+=1
		var lot:=Parking.lot_instance(prop)
		if Parking.review(lot,bounded,e.authoring.doc.props,solids)==Parking.review(lot,exhaustive,e.authoring.doc.props):exact+=1
	check("parking_spatial_broadphase_exact_all_authored_lots",total>=61 and exact==total,[exact,total])
	check("testing_publication_never_modified",FileAccess.get_sha256(Pub.MANIFEST)==published_sha)
	print("NATIVE EDITOR INCREMENTAL EDIT: ","PASS" if failures==0 else "FAIL")
	e.close_editor();scene.queue_free();await frames(2);quit(0 if failures==0 else 1)
