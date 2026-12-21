extends SceneTree
const Report = preload("res://scripts/dev/qa_report.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var world: Node = main.ground
	world.set_performance_debug(true)
	world._update_performance_display()
	if not world.performance_label.text.contains("Shift+F7"):
		printerr("FAIL missing QA export instruction"); quit(1); return
	var event := InputEventKey.new()
	event.keycode = KEY_F7
	event.pressed = true
	event.shift_pressed = true
	world._unhandled_input(event)
	if not world.performance_label.text.contains("QA saved:"):
		printerr("FAIL missing QA export feedback"); quit(1); return
	var snapshot := Report.snapshot(world, 20.0)
	if snapshot.physics_ticks_per_second != 120 or snapshot.world.roads <= 0:
		printerr("FAIL real world QA snapshot"); quit(1); return
	if DisplayServer.get_name() != "headless" and not OS.get_environment("STREETBOUND_QA_OUTPUT").is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("STREETBOUND_QA_OUTPUT").path_join("qa-dashboard.png"))
	# Let the dummy audio driver release its last engine samples at exit.
	main.queue_free()
	await create_timer(.35).timeout
	await process_frame
	await process_frame
	print("QA DASHBOARD: PASS")
	quit(0)
