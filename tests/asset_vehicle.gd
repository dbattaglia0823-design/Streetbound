extends SceneTree
## Test-only cache overrides. Never write a vehicle definition, texture or save.
const Traffic = preload("res://scripts/world/traffic_car.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var candidate := preload("res://scripts/visual/skyline_assets.gd").preview_enabled()
	var car: VehicleController2D = load("res://scenes/vehicle.tscn").instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	var entry := Catalog.find_by_id("acura-integra").duplicate(true)
	var standard := Traffic.civilian_display_size_px(9)
	if candidate:
		entry.texture="res://assets/Skyline/acura-integra-top.webp"
		var art: Dictionary = Traffic.appearance_for(9).duplicate()
		var alt := load("res://assets/Skyline/traffic-09-top.webp") as Texture2D
		art.texture=alt
		art.region=Traffic._visible_alpha_bounds(alt.get_image())
		# Record drift before preserving the stock aspect for the rig preview.
		var trial: Vector2=art.region.size
		print("BOX ASPECT stock ",art.aspect," measured ",trial)
		Traffic.art_cache[9]=art
	if not Catalog.select(car,entry):
		quit(1)
		return
	var van:=Traffic.new()
	van.model_index=9
	root.add_child(van)
	if candidate:
		# Region now uses the study resolution. Keep the original physical dimensions.
		var sprite:Sprite2D=van.get_node("VehicleArtwork")
		sprite.scale=standard/sprite.region_rect.size
	car.position=Vector2(-67,0)
	van.position=Vector2(67,0)
	var cam:=Camera2D.new()
	cam.zoom=Vector2(3.7,3.7)
	root.add_child(cam)
	cam.make_current()
	var capsule: CapsuleShape2D=car.get_node("CollisionShape2D").shape
	var cargo: CapsuleShape2D=van.get_node("VehicleCollider").shape
	var rig: Node2D=car.get_node("Art/Wheels")
	var size:=Catalog.display_size_px(entry)
	# Traffic._add_sprite refits the provisional capsule after alpha cropping.
	var expected_r:=clampf(standard.x*.44,8.0,standard.x*.45)
	var player_ok:=is_equal_approx(capsule.radius,size.x*.425) and is_equal_approx(capsule.height,maxf(capsule.radius*2.05,size.y*.88))
	var box_ok:=is_equal_approx(cargo.radius,expected_r) and is_equal_approx(cargo.height,maxf(expected_r*2.1,standard.y*.95))
	if not player_ok or not box_ok or rig._base_points.size()!=4:
		printerr("FAIL vehicle fit ",player_ok," ",box_ok," ",rig._base_points)
		quit(1)
		return
	print("VEHICLE FIT ",capsule.radius," ",capsule.height," ",cargo.radius," ",cargo.height," ",rig._base_points)
	for label in ["fleet","collision"]:
		if label=="collision":
			for node in [car.get_node("CollisionShape2D"),van.get_node("VehicleCollider")]:
				var shape: CapsuleShape2D=node.shape
				var line:=Line2D.new()
				node.get_parent().add_child(line)
				line.transform=node.transform
				line.default_color=Color("4fffee")
				line.width=.87
				line.closed=true
				line.z_index=800
				for side in [-1,1]:
					for i in 33:
						var angle:float=PI*i/32
						line.add_point((Vector2(cos(angle),sin(angle))*shape.radius+Vector2(0,shape.height/2-shape.radius))*side)
		for f in 5:await process_frame
		await RenderingServer.frame_post_draw
		var img:=root.get_texture().get_image()
		img.resize(832,520,Image.INTERPOLATE_LANCZOS)
		var payload:=Marshalls.raw_to_base64(img.save_webp_to_buffer(true,.94))
		for offset in range(0,payload.length(),4096):
			print("VEHICLEVIEW ",label," ",payload.substr(offset,4096))
	print("VEHICLE PASS")
	quit()
