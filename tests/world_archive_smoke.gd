extends SceneTree

## The immutable authored snapshot loads through the reusable v2 editor preview.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func expect_test(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _check() -> void:
	var adapter: Script = load("res://worlds/world_loader.gd")
	expect_test(adapter != null, "Archived Godot world loader should parse")
	if adapter == null:
		quit(1)
		return
	var world: Node2D = adapter.new()
	world.set("build_collision", false)
	root.add_child(world)
	var ok: bool = world.call("load_world", "res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json")
	expect_test(ok, "Testing Map v2 source should load unchanged")
	if ok:
		expect_test(world.call("get_world_size") == Vector2(1500, 1200), "World dimensions unchanged")
		expect_test((world.call("get_road_paths") as Array).size() == 29, "All 29 authored roads preserved")
		expect_test((world.call("get_intersections") as Array).size() > 0, "Automatic road junctions preserved")
		expect_test((world.call("get_markers", "dealership") as Array).size() == 4, "All four dealers preserved")
		expect_test((world.call("get_markers", "fuel") as Array).size() == 1, "Fuel stop preserved")
		expect_test((world.world_data.get("races",[]) as Array).size() == 3, "All three authored races preserved")
	world.queue_free()
	if failures.is_empty():
		print("STREETBOUND_ACTIVE_ARCHIVE_PASS")
		quit(0)
	else:
		print("STREETBOUND_ACTIVE_ARCHIVE_FAIL ",failures.size())
		quit(1)
