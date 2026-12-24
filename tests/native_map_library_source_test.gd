extends SceneTree
## Check the shipped compact preset using the real native map-source validator.
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Switcher=preload("res://scripts/dev/native_map_switcher.gd")
const Art=preload("res://scripts/world/coast_art.gd")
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
	# Historical SVGs were removed when PNG artwork was introduced. Keep
	# exact old references usable, including transform/collision fields.
	var legacy:=Library.create("Legacy nature fixture",1200,1000,"grass")
	var placed:Array=[]
	for pair in [["Oak","oak"],["Pine","pine"],["Palm","palm"],["Rock","rock"]]:
		var path: String="Map Building Assets/Nature/%s.svg"%pair[0]
		var id: String="project-"+path.sha256_text().substr(0,24)
		placed.append({"id":"prop-legacy-"+str(pair[0]),"name":str(pair[0]),"type":pair[1],"assetPath":path,"assetId":id,"assetSize":[7.0,6.0],"assetCollision":"solid","x":300.5+placed.size()*30,"y":401.5,"scale":1.2,"rotation":33.0})
		check("legacy_original_art_resolves_"+str(pair[0]),Art.standalone_path(path)=="res://assets/"+path and Art.project_sprite(path)!=null and Art.legacy_map_art_path(path))
	legacy.props=placed
	var before:=JSON.stringify(legacy)
	check("legacy_source_cleanup_is_lossless",Switcher.clean_stale_art(legacy).is_empty() and JSON.stringify(legacy)==before and session._valid_source(legacy))
	var legacy_file:=Library.save(legacy,"native-legacy-nature.world.json")
	var legacy_reopened:=Library.load_map(legacy_file)
	var expected_payload:=JSON.stringify(legacy,"\t",true,true)
	check("legacy_map_writable_roundtrip",not legacy_file.is_empty() and FileAccess.get_sha256(folder.path_join(legacy_file))==expected_payload.sha256_text() and legacy_reopened==JSON.parse_string(expected_payload) and session._valid_source(legacy_reopened))
	var unknown:Dictionary=legacy.props[0].duplicate(true)
	unknown.id="prop-unknown";unknown.assetPath="Map Building Assets/Nature/NoSuchStreetboundTree.svg";unknown.assetId="project-"+str(unknown.assetPath).sha256_text().substr(0,24)
	legacy.props.append(unknown)
	before=JSON.stringify(legacy)
	var issues:=Switcher.clean_stale_art(legacy)
	check("unknown_asset_flagged_and_preserved",issues.size()==1 and issues[0].contains(str(unknown.assetPath)) and JSON.stringify(legacy)==before)
	if not legacy_file.is_empty():DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(legacy_file)))
	if not saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(saved)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	print("NATIVE MAP LIBRARY SOURCE: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
