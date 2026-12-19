extends SceneTree
## Compare final rendered wheel coordinates and colliders with the original rig.
const Traffic=preload("res://scripts/world/traffic_car.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Skyline=preload("res://scripts/visual/skyline_assets.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Finish=preload("res://scripts/visual/motor_finish.gd")
const ROSTER=["traffic-00","traffic-01","traffic-03","traffic-04","traffic-05","acura-integra","chevrolet-corvette-c8","subaru-brz","subaru-baja","audi-sport-quattro-s1","traffic-02","traffic-06","traffic-08","traffic-09","traffic-07","subaru-wrx-sti-2013","subaru-wrx-sti-2015","acura-integra-type-r","acura-tlx","police-crown-vic","police-explorer"]

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var original:bool="--skyline-original" in OS.get_cmdline_user_args()
	var study:bool="--study" in OS.get_cmdline_user_args()
	var world:=MorrowCoast.new()
	var selected:=Publication.current()
	if selected.published:world.archive_override_path=str(selected.archive)
	root.add_child(world)
	var center:=Vector2(1287.89,729.714)*20.0
	for item in world.data.props:
		if item.get("kind","")=="parked_car":
			center=Vector2(item.p[0],item.p[1])*20.0+Vector2(0,155)
			break
	var camera:=Camera2D.new()
	root.add_child(camera)
	camera.position=center
	camera.zoom=Vector2.ONE*4.5
	camera.make_current()
	for tick in 25:
		world.stream_at(center)
		await process_frame
	for key in ROSTER:
		var k:=str(key)
		var path:="res://assets/Skyline/"+k+".webp"
		var trial:bool=study and not original and not Skyline.active(k) and ResourceLoader.exists(path)
		var node:Node2D
		var shape:CapsuleShape2D
		var body:Sprite2D
		var hubs:Array=[]
		var size:Vector2
		if k.begins_with("police-"):
			var model:Dictionary={}
			for unit in Traffic.patrol_models():
				if unit.id==k:model=unit
			if model.is_empty():
				quit(1)
				return
			var car:=Traffic.new()
			car.patrol_model=model
			root.add_child(car)
			body=car.get_node("VehicleArtwork")
			shape=car.get_node("VehicleCollider").shape
			size=Catalog.display_size_px(model)
			if trial:
				body.texture=load(path)
				body.region_rect=Rect2(Vector2.ZERO,body.texture.get_size())
				body.scale=size/body.texture.get_size()
			node=car
		elif k.begins_with("traffic-"):
			var slot:=int(k.right(2))
			var art:=Traffic.appearance_for(slot)
			print("CROP ",k," ",art.region," ",art.aspect)
			if trial:
				art.texture=load(path)
				art.region=Rect2i(Vector2i.ZERO,art.texture.get_size())
			var car:=Traffic.new()
			car.model_index=slot
			root.add_child(car)
			shape=car.get_node("VehicleCollider").shape
			body=car.get_node("VehicleArtwork")
			size=Traffic.civilian_display_size_px(slot)
			if trial:body.scale=size/Vector2(art.region.size)
			node=car
		else:
			var car:VehicleController2D=load("res://scenes/vehicle.tscn").instantiate()
			root.add_child(car)
			var entry:=Catalog.find_by_id(k).duplicate(true)
			if not Catalog.select(car,entry):
				quit(1)
				return
			size=Catalog.display_size_px(entry)
			var wheels:Node2D=car.get_node("Art/Wheels")
			body=car.get_node("Art/Sprite")
			shape=car.get_node("CollisionShape2D").shape
			hubs=wheels._base_points.duplicate()
			print("BOUNDS ",k," ",wheels.visible_bounds," ",wheels.tire_size)
			if trial:
				body.texture=load(path)
				body.position=Vector2.ZERO
				body.scale=size/body.texture.get_size()
				car.get_node("Art").sync_body_rest_pose()
			node=car
		node.set_physics_process(false)
		node.position=center
		node.reset_physics_interpolation()
		if (not original and (trial or Skyline.active(k)))!=(body.texture.resource_path==path):
			printerr("FAIL route ",k," ",body.texture.resource_path)
			quit(1)
			return
		print("RIG ",k," ",size," ",shape.radius," ",shape.height," ",hubs)
		print("BODY ",k," ",body.texture.resource_path)
		if k.begins_with("traffic-") and absf(body.rotation)<.01 and not (body.region_rect.size*body.scale).is_equal_approx(size):
			printerr("FAIL traffic body ",k)
			quit(1)
			return
		if (trial or Skyline.active(k) or (original and ResourceLoader.exists(path))) and (not study or k not in Skyline.APPROVED):
			for view in ["road","rain","fit"]:
				if view=="fit":
					_outline(node,shape,hubs)
				Finish.sample_world(22.0 if view=="rain" else 12.0,.91 if view=="rain" else .0,.87 if view=="rain" else .0)
				for f in 3:await process_frame
				await RenderingServer.frame_post_draw
				var viewport:=root.get_texture().get_image()
				var h:=viewport.get_height()
				var img:=viewport.get_region(Rect2i((viewport.get_width()-h)/2,0,h,h))
				img.resize(384,384,Image.INTERPOLATE_LANCZOS)
				var payload:=Marshalls.raw_to_base64(img.save_webp_to_buffer(true,.93))
				for offset in range(0,payload.length(),4096):
					print("VEHICLEVIEW ",k,"-",view," ",payload.substr(offset,4096))
		node.queue_free()
		await process_frame
	print("FLEET PASS ",ROSTER.size())
	quit(0 if world.failed_chunks.is_empty() else 1)

func _outline(node:Node2D,shape:CapsuleShape2D,hubs:Array)->void:
	var line:=Line2D.new()
	node.add_child(line)
	line.default_color=Color("4fffee")
	line.width=.68
	line.closed=true
	line.z_index=800
	for side in [-1,1]:
		for i in 33:
			var a:float=PI*i/32
			line.add_point((Vector2(cos(a),sin(a))*shape.radius+Vector2(0,shape.height/2-shape.radius))*side)
	for p in hubs:
		for v in [Vector2.RIGHT,Vector2.UP]:
			var crosshair:=Line2D.new()
			node.add_child(crosshair)
			crosshair.points=PackedVector2Array([p-v*4,p+v*4])
			crosshair.width=.68
			crosshair.z_index=801
			crosshair.default_color=Color("ffbd4a")
