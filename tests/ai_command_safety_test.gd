extends SceneTree
const Driver = preload("res://scripts/world/race_ai_driver.gd")
const Vehicle = preload("res://scenes/vehicle.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var car: VehicleController2D = Vehicle.instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	var driver := Driver.new()
	root.add_child(driver)
	driver.set_physics_process(false)
	driver.setup(car, PackedVector2Array([Vector2.ZERO,Vector2(0,-2000)]))
	driver.launch()
	car.command = Vector4(0.8,0,0.5,0)
	driver.setup(car, PackedVector2Array())
	if driver.active or car.command != Vector4.ZERO:
		printerr("FAIL invalid setup retained active input: ",car.command)
		quit(1); return
	driver.active = true
	car.command = Vector4(0.8,0,0.5,0)
	driver._physics_process(1.0/120.0)
	if driver.active or car.command != Vector4.ZERO:
		printerr("FAIL lost route retained active input: ",car.command)
		quit(1); return
	print("AI COMMAND SAFETY: PASS")
	quit(0)
