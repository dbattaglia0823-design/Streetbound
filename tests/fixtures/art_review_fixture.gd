extends RefCounted
## Disposable QA fixture: only the existing Test Drive allowlist is used.
const SOURCE="res://.runtime/art-review-fixture.stream.json"
const FLEET_CENTER_M=Vector2(500,402)

static func stage() -> String:
	if not FileAccess.file_exists(SOURCE):
		push_error("Run python3 -B tests/build_art_review_fixture.py before the art comparison.")
		return ""
	var path:="user://streetbound-maps/art-review-%d.stream.json"%Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(SOURCE),ProjectSettings.globalize_path(path))!=OK:
		push_error("Unable to stage isolated art fixture.")
		return ""
	return path

static func destroy(path: String) -> void:
	if path.begins_with("user://streetbound-maps/art-review-"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

static func open_world(root_node: Node) -> MorrowCoast:
	var file:=stage()
	if file.is_empty():return null
	var world:=MorrowCoast.new()
	world.archive_override_path=file
	root_node.add_child(world)
	destroy(file)
	if not world.initialization_complete or str(world.data.get("name",""))!="Art review fixture (QA only)":
		world.queue_free()
		push_error("Isolated art fixture failed the production world loader.")
		return null
	return world
