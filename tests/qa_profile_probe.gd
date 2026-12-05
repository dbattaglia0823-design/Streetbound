extends SceneTree
## Fail closed before any save-writing integration process is launched.
func _initialize() -> void:
	var expected := OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\", "/").simplify_path().to_lower()
	var actual := OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower()
	if expected.is_empty() or not actual.begins_with(expected + "/") or Engine.physics_ticks_per_second != 120:
		printerr("FAIL QA profile isolation: ", actual)
		quit(1)
		return
	print("QA PROFILE: PASS")
	quit(0)
