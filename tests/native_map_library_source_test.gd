extends SceneTree
## Check the shipped compact preset using the real native map-source validator.
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const PRESET="res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json"
var failures: Array[String]=[]

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)

func _run() -> void:
	var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(PRESET))
	check("active_source_reads_as_dictionary",parsed is Dictionary)
	if not parsed is Dictionary:
		quit(1)
		return
	var doc: Dictionary=parsed
	var session=Session.new()
	check("real_native_map_validator_accepts_preset",session._valid_source(doc))
	check("active_map_is_user_editable",doc.get("customMap",false) and int(doc.world.width)==1500 and int(doc.world.height)==1200)
	check("all_authored_roads_scenery_and_terrain_preserved",doc.roads.size()==29 and doc.props.size()>700 and doc.regions.size()>=4)
	check("user_spawn_is_preserved",doc.markers.any(
		func(m):return str(m.get("type",""))=="player_spawn"))
	check("valid_editor_events",doc.races.size()==3)
	check("authored_guardrail_survives",doc.props.any(
		func(p):return str(p.get("type",""))=="guardrail"))
	var folder: String="user://active-map-ci-%d"%Time.get_ticks_usec()
	OS.set_environment("STREETBOUND_MAP_LIBRARY",folder)
	var saved: String=Library.save(doc,"native-active-library-copy.world.json")
	check("bundled_source_copies_to_writable_library",not saved.is_empty())
	var reopened: Dictionary=Library.load_map(saved)
	check("writable_native_source_preserves_road_and_scenery",reopened.get("roads",[]).size()==doc.roads.size() and reopened.get("props",[]).size()==doc.props.size() and str(reopened.get("name",""))=="Testing Map")
	check("native_library_lists_copied_preset",Library.list_maps().any(
		func(m):return str(m.get("file",""))=="native-active-library-copy.world.json"))
	if not saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(saved)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	print("NATIVE MAP LIBRARY SOURCE: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
