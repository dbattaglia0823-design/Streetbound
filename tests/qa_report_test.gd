extends SceneTree
const Report = preload("res://scripts/dev/qa_report.gd")

class Fixture extends Node:
	var vehicle: Node2D
	var archive_audit := {"status": "PASS"}
	var data := {"roads": [1], "props": [1, 2]}
	var chunks := {}
	var failed_chunks := {}
	var world_init_ms := 12.0
	var max_chunk_build_usec := 3000
	func active_chunk_count() -> int:
		return 0
	func frame_statistics() -> Dictionary:
		return {"samples": 0}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := Fixture.new()
	root.add_child(world)
	world.vehicle = Node2D.new()
	world.add_child(world.vehicle)
	world.vehicle.position = Vector2(100, 200)
	for i in range(25):
		world.failed_chunks[i] = "fixture"
	var report := Report.snapshot(world, 20.0)
	if report.position_m != [5.0, 10.0] or report.world.failed_chunk_count != 25 or report.world.failed_chunk_sample.size() != 20:
		push_error("QA snapshot values incorrect")
		quit(1)
		return
	var result := Report.export_report(world, "user://qa-report-test", 20.0)
	if not result.ok:
		push_error("QA export failed")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(result.path))
	DirAccess.remove_absolute(result.path)
	if not parsed is Dictionary or parsed.get("schema_version") != 1:
		push_error("QA report invalid JSON")
		quit(1)
		return
	world.free()
	print("QA report test passed")
	quit(0)
