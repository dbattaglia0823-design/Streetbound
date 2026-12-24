extends SceneTree
## Explicit isolated QA publication. Run only from a disposable checkout.
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->bool:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("NATIVE ASYNC PUBLISHER: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or not OS.get_environment("STREETBOUND_QA_DISPOSABLE_PUBLISH")=="1":
		quit(1);return
	var folder:="user://async-publisher-qa"
	OS.set_environment("STREETBOUND_MAP_LIBRARY",folder)
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH",folder+"/draft.json")
	var before:=Publication.current()
	var before_archive:=FileAccess.get_sha256(before.archive)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(scene);current_scene=scene
	for i in 8:await process_frame
	var e:Node=scene.native_world_editor
	var switcher:RefCounted=e.map_switcher
	if not check("actual_native_editor_ready",e.active and e.source_ready):finish();return
	if not check("native_bundled_haven_open",switcher.open_catalog(e,"haven-reach.world.json") and switcher.custom):finish();return
	var edited:Dictionary=e.authoring.doc.duplicate(true)
	edited.name="Haven Reach QA edit"
	if not check("valid_source_change",e.authoring._commit(edited)):finish();return
	var started:=Time.get_ticks_msec()
	if not check("publish_starts_async",switcher._publish(e,false) and e.bridge.phase=="publishing_custom"):finish();return
	check("draft_saved_before_publish",not e.authoring.dirty)
	check("source_edit_locked_during_publish",e._editing_locked())
	check("duplicate_publish_rejected",not switcher._publish(e,false))
	check("duplicate_save_rejected",not switcher.save_current(e,true))
	e.close_editor()
	check("cannot_close_during_publication",e.active and current_scene==scene)
	var frames:=0
	while e.bridge.phase=="publishing_custom" and Time.get_ticks_msec()-started<30000:
		frames+=1
		await process_frame
	check("editor_keeps_processing_during_publish",frames>1)
	check("native_publisher_committed_haven_revision",e.bridge.phase=="" and Publication.current().id=="haven-reach.world.json" and Publication.current().name=="Haven Reach QA edit")
	check("previous_testing_archive_immutable",FileAccess.get_sha256(before.archive)==before_archive)
	finish()
