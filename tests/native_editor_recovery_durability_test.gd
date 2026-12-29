extends SceneTree
const Library=preload("res://scripts/dev/native_map_library.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func editor_selector_check(e:Node,file:String)->void:
	e.map_switcher.reload_list()
	var actual:bool=false;var invalid:bool=false
	for index in e.map_switcher.selector.item_count:
		var value:=str(e.map_switcher.selector.get_item_metadata(index))
		if value==file:actual=e.map_switcher.selector.get_item_text(index).contains("recovery")
		elif value=="unrecoverable.world.json":invalid=true
	check("invalid_saved_with_valid_recovery_is_discoverable",actual)
	check("no_invalid_unrecoverable_map_listed",not invalid)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://qa-recovery.json")
	var pointer:=FileAccess.get_sha256(Publication.MANIFEST)
	root.size=Vector2i(1440,900)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);current_scene=scene;await frames(20)
	var e:Node=scene.native_world_editor
	# Published standalone uses a separate existing provenance envelope. It
	# must also preserve a previous good journal and retry the same revision.
	var original:Dictionary=e.authoring.doc.props[0].duplicate(true)
	var baseline_fingerprint:String=e.authoring._fingerprint(e.authoring.doc)
	var stand_path:String=e.recovery_path
	check("published_first_edit",e.authoring.edit_entity(str(original.id),{"rotation":float(original.rotation)+3},Vector2(original.x,original.y)));e._refresh_authoring()
	var stand_sha:=FileAccess.get_sha256(stand_path)
	check("published_good_journal_exists",not stand_sha.is_empty())
	check("published_block_temp_write",DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(stand_path+".tmp"))==OK)
	check("published_second_edit",e.authoring.edit_entity(str(original.id),{"rotation":float(original.rotation)+6},Vector2(original.x,original.y)));e._refresh_authoring()
	var stand_target:String=e.authoring._fingerprint(e.authoring.doc)
	check("published_previous_good_journal_intact",FileAccess.get_sha256(stand_path)==stand_sha)
	e._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST);await frames(2)
	check("published_failed_close_keeps_editor_open",e.active and e.authoring_notice.text.contains("Could not safely close"))
	check("published_remove_transient_failure",DirAccess.remove_absolute(ProjectSettings.globalize_path(stand_path+".tmp"))==OK)
	e._refresh_authoring()
	var stand_doc:Variant=JSON.parse_string(FileAccess.get_file_as_string(stand_path))
	check("published_same_revision_retry_exact",stand_doc is Dictionary and e.authoring._fingerprint(stand_doc.doc)==stand_target)
	e._undo();e._undo()
	check("published_undo_initial_and_cleanup",e.authoring._fingerprint(e.authoring.doc)==baseline_fingerprint and not FileAccess.file_exists(stand_path) and not e.authoring.dirty)
	check("actual_crown_fresh_copy",e.map_switcher.import_fresh_copy(e,"crown-harbor.world.json"))
	await frames(15)
	var initial:String=e.authoring._fingerprint(e.authoring.doc)
	var id:String="prop-ch-row-1020-900-south-24-15-13"
	var prop:Dictionary=e.authoring.prop_at_id(id).duplicate(true)
	var file:String=e.map_switcher.current_file
	var source:=Library.folder().path_join(file)
	var journal:=source+".draft.json"
	var saved_sha:=FileAccess.get_sha256(source)
	var started:=Time.get_ticks_usec()
	check("first_real_prop_edit",e.authoring.edit_entity(id,{"rotation":float(prop.rotation)+5},Vector2(prop.x,prop.y)));e._refresh_authoring()
	var first_fp:String=e.authoring._fingerprint(e.authoring.doc)
	check("initial_draft_written",e.authoring._fingerprint(Library.read_recovery(journal).get("doc",{}))==first_fp, (Time.get_ticks_usec()-started)/1000.0)
	var old_journal:=FileAccess.get_sha256(journal)
	# Directory occupying the temp file deterministically reproduces I/O failure
	# without permissions tricks or touching the user's files.
	check("inject_transient_journal_write_failure",DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(journal+".tmp"))==OK)
	check("second_real_prop_edit",e.authoring.edit_entity(id,{"rotation":float(prop.rotation)+10},Vector2(prop.x,prop.y)));e._refresh_authoring()
	var target:String=e.authoring._fingerprint(e.authoring.doc)
	check("previous_good_journal_survives_failed_write",FileAccess.get_sha256(journal)==old_journal and target!=first_fp and e.authoring.dirty)
	e._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await frames(2)
	check("failed_recovery_prevents_native_window_close",e.active and e.authoring_notice.text.contains("Could not safely close"),e.authoring_notice.text)
	check("remove_transient_failure",DirAccess.remove_absolute(ProjectSettings.globalize_path(journal+".tmp"))==OK)
	e._refresh_authoring()
	var recovered:Variant=Library.read_recovery(journal).get("doc",{})
	check("same_revision_retries_failed_durable_write",recovered is Dictionary and e.authoring._fingerprint(recovered)==target,[e.map_switcher.recovery_revision,e.authoring.edit_revision])
	check("save_failure_fixture",DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(source+".tmp"))==OK)
	check("failed_save_keeps_previous_saved_and_dirty_draft",not e.map_switcher.save_current(e,false) and FileAccess.get_sha256(source)==saved_sha and e.authoring._fingerprint(e.authoring.doc)==target and e.authoring.dirty)
	check("failed_native_catalog_switch_retains_current_dirty_source",not e.map_switcher.open_catalog(e,"haven-reach.world.json") and e.map_switcher.current_file==file and e.authoring._fingerprint(e.authoring.doc)==target and e.authoring.dirty)
	check("remove_transient_save_failure",DirAccess.remove_absolute(ProjectSettings.globalize_path(source+".tmp"))==OK)
	check("save_retry_succeeds",e.map_switcher.save_current(e,false) and not e.authoring.dirty and not FileAccess.file_exists(journal) and FileAccess.get_sha256(source)!=saved_sha)
	check("actual_crown_saved_source_roundtrip",e.map_switcher.open_saved(e,file) and e.authoring._fingerprint(e.authoring.doc)==target and not e.authoring.dirty)
	# Simulate a second independently saved revision while the private journal
	# remains on disk (e.g. another editor session, or failed journal cleanup).
	check("create_recovery_from_saved_revision",e.authoring.edit_entity(id,{"rotation":float(prop.rotation)+15},Vector2(prop.x,prop.y)));e._refresh_authoring()
	var stale_sha:=FileAccess.get_sha256(journal)
	var newer:Dictionary=Library.load_map(file);newer.name="Independent saved revision"
	check("newer_independent_saved_source",Library.save(newer,file)==file)
	check("reopen_authoritative_newer_source",e.map_switcher.open_saved(e,file) and e.authoring.doc.name==newer.name and not e.authoring.dirty,[e.authoring.doc.name,e.authoring.dirty,stale_sha])
	var found_conflict:=false
	for name in DirAccess.get_files_at(Library.folder()):
		if name.begins_with(file+".draft.json.conflict-") and FileAccess.get_sha256(Library.folder().path_join(name))==stale_sha:found_conflict=true
	check("stale_recovery_exact_bytes_preserved_and_visible",found_conflict and e.authoring_notice.text.contains("kept separately"),e.authoring_notice.text)
	# A corrupt source must retain the valid committed recovery rather than
	# deleting it as a clean draft while the editor scene opens.
	var active_prop:Dictionary=e.authoring.prop_at_id(id)
	# An older bare journal remains readable and upgrades without losing data.
	var legacy_doc:Dictionary=Library.load_map(file);legacy_doc.name="Legacy recovery draft"
	check("legacy_raw_journal_written",Library.write_recovery(journal,JSON.stringify(legacy_doc)))
	check("legacy_raw_recovered_as_dirty",e.map_switcher.open_saved(e,file) and e.authoring.doc.name==legacy_doc.name and e.authoring.dirty and Library.read_recovery(journal).get("saved_sha","")==FileAccess.get_sha256(source))
	check("save_legacy_recovered_draft",e.map_switcher.save_current(e,false) and not e.authoring.dirty)
	check("new_recovery_before_source_corruption",e.authoring.edit_entity(id,{"rotation":float(active_prop.rotation)+5},Vector2(active_prop.x,active_prop.y)));e._refresh_authoring()
	var recovery_fp:String=e.authoring._fingerprint(e.authoring.doc)
	var broken:=FileAccess.open(source,FileAccess.WRITE);broken.store_string("{corrupt private fixture");broken.close()
	var corrupt_sha:=FileAccess.get_sha256(source)
	var orphan:=FileAccess.open(Library.folder().path_join("unrecoverable.world.json"),FileAccess.WRITE);orphan.store_string("{invalid private fixture");orphan.close()
	editor_selector_check(e,file)
	check("invalid_source_recovers_exact_dirty_draft",e.map_switcher.open_saved(e,file) and e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==recovery_fp)
	check("invalid_recovered_draft_stays_durable_without_overwrite",FileAccess.file_exists(journal) and FileAccess.get_sha256(source)==corrupt_sha)
	var rescued_prop:Dictionary=e.authoring.prop_at_id(id)
	check("edit_recovered_invalid_source",e.authoring.edit_entity(id,{"rotation":float(rescued_prop.rotation)+5},Vector2(rescued_prop.x,rescued_prop.y)));e._refresh_authoring()
	e._undo()
	check("undo_recovered_invalid_source_remains_dirty",e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==recovery_fp and FileAccess.file_exists(journal) and FileAccess.get_sha256(source)==corrupt_sha)
	check("explicit_save_repairs_corrupt_source",e.map_switcher.save_current(e,false) and e.map_switcher.open_saved(e,file) and not e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==recovery_fp)
	var malformed:=FileAccess.open(journal,FileAccess.WRITE);malformed.store_string("{invalid private recovery fixture");malformed.close()
	var malformed_sha:=FileAccess.get_sha256(journal)
	check("malformed_recovery_does_not_replace_saved",e.map_switcher.open_saved(e,file) and not e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==recovery_fp)
	var malformed_preserved:=false
	for name in DirAccess.get_files_at(Library.folder()):
		if name.begins_with(file+".draft.json.conflict-") and FileAccess.get_sha256(Library.folder().path_join(name))==malformed_sha:malformed_preserved=true
	check("malformed_recovery_exact_bytes_preserved_and_flagged",malformed_preserved and e.authoring_notice.text.contains("could not be validated"),e.authoring_notice.text)
	var last_prop:Dictionary=e.authoring.prop_at_id(id)
	check("create_recovery_before_empty_source",e.authoring.edit_entity(id,{"rotation":float(last_prop.rotation)+5},Vector2(last_prop.x,last_prop.y)));e._refresh_authoring()
	var zero_recovery_fp:String=e.authoring._fingerprint(e.authoring.doc)
	var empty_file:=FileAccess.open(source,FileAccess.WRITE);empty_file.close()
	var zero_sha:=FileAccess.get_sha256(source)
	check("actual_empty_corrupt_source_fixture",zero_sha=="".sha256_text())
	editor_selector_check(e,file)
	check("empty_source_recovers_exact_dirty_draft",e.map_switcher.open_saved(e,file) and e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==zero_recovery_fp)
	check("empty_source_explicit_save_repairs",e.map_switcher.save_current(e,false) and e.map_switcher.open_saved(e,file) and not e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==zero_recovery_fp)
	var zero_backup:=false
	for name in Library.backups(file):
		if FileAccess.get_sha256(Library.backup_folder(file).path_join(name))==zero_sha:zero_backup=true
	check("empty_corrupt_bytes_backed_up_exactly",zero_backup)
	# A freshly authored integer-valued source used to be silently rewritten
	# as floats on a subsequent clean Save/F6, creating a useless backup.
	var sw:RefCounted=e.map_switcher
	sw.map_name.text="Clean integer source";sw.width.value=1000;sw.height.value=800;sw.create_map(e)
	var clean_file:String=sw.current_file
	var clean_path:=Library.folder().path_join(clean_file)
	var clean_sha:=FileAccess.get_sha256(clean_path)
	var clean_backups:=Library.backups(clean_file).size()
	check("clean_source_reopen",sw.open_saved(e,clean_file) and not e.authoring.dirty)
	check("clean_save_preserves_raw_bytes_and_backup_count",sw.save_current(e,false) and FileAccess.get_sha256(clean_path)==clean_sha and Library.backups(clean_file).size()==clean_backups)
	var newer_clean:Dictionary=Library.load_map(clean_file);newer_clean.name="Externally changed clean map"
	check("external_clean_save_fixture",Library.save(newer_clean,clean_file)==clean_file)
	var external_sha:=FileAccess.get_sha256(clean_path)
	check("clean_stale_save_does_not_overwrite_newer_source",not sw.save_current(e,false) and FileAccess.get_sha256(clean_path)==external_sha and e.authoring_notice.text.contains("changed outside"))
	# A dirty stale editor must not overwrite another saved revision or its
	# recovery journal, and its own edits must stay recoverable.
	check("dirty_conflict_reopen_newer_source",sw.open_saved(e,clean_file))
	var dirty_doc:Dictionary=e.authoring.doc.duplicate(true);dirty_doc.name="Unsaved local edit"
	check("dirty_conflict_create_local_edit",e.authoring._commit(dirty_doc));e._refresh_authoring()
	var dirty_fingerprint:String=e.authoring._fingerprint(e.authoring.doc)
	var newer_dirty:Dictionary=Library.load_map(clean_file);newer_dirty.name="New externally saved map"
	check("external_dirty_save_fixture",Library.save(newer_dirty,clean_file)==clean_file)
	var newer_sha:=FileAccess.get_sha256(clean_path)
	var newer_journal:=clean_path+".draft.json"
	var external_draft:Dictionary=newer_dirty.duplicate(true);external_draft.name="External unsaved edit"
	check("external_newer_journal_written",Library.write_recovery(newer_journal,Library.recovery_payload(external_draft,newer_sha)))
	var newer_journal_sha:=FileAccess.get_sha256(newer_journal)
	check("dirty_stale_save_rejected",not sw.save_current(e,false) and FileAccess.get_sha256(clean_path)==newer_sha and e.authoring.dirty and e.authoring._fingerprint(e.authoring.doc)==dirty_fingerprint and e.authoring_notice.text.contains("changed outside"))
	var retained_local:=false
	for entry in DirAccess.get_files_at(Library.folder()):
		if entry.begins_with(clean_file+".draft.json.conflict-"):
			var retained:Dictionary=Library.read_recovery(Library.folder().path_join(entry))
			if not retained.is_empty() and e.authoring._fingerprint(retained.doc)==dirty_fingerprint:retained_local=true
	check("dirty_stale_save_keeps_both_journals",retained_local and FileAccess.get_sha256(newer_journal)==newer_journal_sha)
	var later_doc:Dictionary=e.authoring.doc.duplicate(true);later_doc.name="Subsequent stale local edit"
	check("later_stale_edit",e.authoring._commit(later_doc));e._refresh_authoring()
	check("stale_auto_recovery_keeps_external_journal",FileAccess.get_sha256(newer_journal)==newer_journal_sha and Library.read_recovery(sw.stale_recovery_path).doc.name==later_doc.name)
	check("normal_play_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==pointer)
	print("CROWN RECOVERY AUDIT: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
