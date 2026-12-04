extends SceneTree
const Pilot = preload("res://scenes/dev/asset_pilot.tscn")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		failures.append(label)

func run() -> void:
	var pilot := Pilot.instantiate()
	root.add_child(pilot)
	await process_frame
	check("generated review scene loads", pilot.ready_for_review)
	if not pilot.ready_for_review:
		quit(1)
		return
	check("three generated surface textures", pilot.textures.size() == 3)
	var car: VehicleController2D = pilot.car
	var config := car.config
	var collider := car.get_node("CollisionShape2D") as CollisionShape2D
	var shape := collider.shape
	var rig: Node2D = car.get_node("Art/Wheels")
	var original: VehicleAppearanceProfile = rig.appearance
	var original_tex: Texture2D = original.body_texture
	check("original vehicle uses four wheel nodes", rig.get_child_count() == 4)
	check("calibration switches appearance", pilot.toggle_calibration() and pilot.candidate_applied)
	check("configuration and collision preserved", car.config == config and collider.shape == shape)
	check("same wheel nodes retained", rig.get_child_count() == 4)
	check("restore original appearance", pilot.toggle_calibration() and not pilot.candidate_applied and rig.appearance == original and rig.appearance.body_texture == original_tex)
	pilot.effects.clear_effects()
	await process_frame
	check("unknown effect rejected", not pilot.effects.play_effect("unknown", Vector2.ZERO))
	check("distant effect rejected", not pilot.effects.play_effect("sparks", Vector2(9999, 0), 0.0, 1.0, Vector2.ZERO))
	for i in 8:
		check("bounded effect accepted " + str(i), pilot.effects.play_effect("sparks", Vector2.ZERO))
	check("ninth effect rejected", not pilot.effects.play_effect("sparks", Vector2.ZERO))
	await create_timer(1.5).timeout
	check("completed effects cleaned up", pilot.effects.get_child_count() == 0)
	pilot.queue_free()
	await process_frame
	print("ASSET PILOT: ", "PASS" if failures.is_empty() else "FAIL " + str(failures))
	quit(0 if failures.is_empty() else 1)
