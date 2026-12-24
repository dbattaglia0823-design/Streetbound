extends SceneTree
## Minimal real native Save-to-Game probe. No renderer, gameplay scene or
## user library required. Run ONLY against a disposable exact project copy.
const Bridge=preload("res://scripts/dev/native_map_bridge.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var old:Dictionary
var old_archive_sha:=""
var old_source_sha:=""
var expected_name:=""
var bridge:Node
func _initialize()->void:call_deferred("_run")
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower().trim_suffix("/")
	var project:=OS.get_environment("STREETBOUND_QA_PROJECT_ROOT").replace("\\","/").simplify_path().to_lower().trim_suffix("/")
	var actual_project:=ProjectSettings.globalize_path("res://").replace("\\","/").simplify_path().to_lower().trim_suffix("/")
	if profile.is_empty() or project.is_empty() or project!=actual_project or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/") or OS.get_environment("STREETBOUND_QA_DISPOSABLE_PUBLISH")!="1":
		push_error("Refusing to publish: disposable project/profile must be explicitly verified.");quit(1);return
	old=Publication.current()
	old_archive_sha=FileAccess.get_sha256(old.archive)
	old_source_sha=FileAccess.get_sha256(old.source)
	var doc:Variant=JSON.parse_string(FileAccess.get_file_as_string(old.source))
	if not doc is Dictionary or old_archive_sha.length()!=64 or old_source_sha.length()!=64:
		quit(1);return
	var baseline:=JSON.stringify(doc).sha256_text()
	expected_name=str(doc.get("name","Map"))+" QA save"
	doc.name=expected_name
	bridge=Bridge.new();root.add_child(bridge)
	bridge.completed.connect(_finished)
	paused=true
	if not bridge.apply_source(doc,baseline,old_archive_sha):
		push_error(str(bridge.last_error));quit(1)
func _finished(ok:bool,message:String,new_sha:String)->void:
	var next:=Publication.current()
	var unchanged:=FileAccess.get_sha256(old.archive)==old_archive_sha and FileAccess.get_sha256(old.source)==old_source_sha
	var passed:bool=ok and next.id==old.id and next.name==expected_name and new_sha.length()==64 and new_sha==FileAccess.get_sha256(next.archive) and new_sha!=old_archive_sha and unchanged
	print("NATIVE MAP SAVE SMOKE: ","PASS" if passed else "FAIL "+message)
	quit(0 if passed else 1)
