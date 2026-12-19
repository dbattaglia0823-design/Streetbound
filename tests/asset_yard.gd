extends SceneTree
## Read an immutable published archive through the production loader, without saving.
const Publication = preload("res://scripts/world/world_publication.gd")
const Skyline = preload("res://scripts/visual/skyline_assets.gd")
const Fit = preload("res://scripts/dev/building_selection_footprint.gd")
const Art = preload("res://scripts/world/coast_art.gd")

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var world:=MorrowCoast.new()
	var selected:=Publication.current()
	if selected.published:world.archive_override_path=str(selected.archive)
	root.add_child(world)
	var camera:=Camera2D.new()
	root.add_child(camera)
	camera.make_current()
	var seen:Dictionary={}
	for prop in world.data.props:
		var path:=str(prop.get("asset_path",""))
		var key:=Skyline.yard_key(path)
		if key.is_empty():continue
		var texture:=Art.project_sprite(path)
		var replacement:=Skyline.drawable(key)
		var size:=Vector2(prop.size[0],prop.size[1])*20.0
		var box:=Fit.collision_rect(texture,size,prop.kind,path)
		if texture==null or not box.has_area() or Skyline.active(key)!=(replacement!=null):
			quit(1)
			return
		var point:=Vector2(prop.p[0],prop.p[1])*20.0
		print("YARD FIT ",key," ",box," ",prop.angle," ",point)
		if seen.has(key) or prop.has("facade_path"):continue
		camera.position=point
		camera.zoom=Vector2.ONE*float({"semitrailer":2.03,"pallets":5.5,"bush2":1.84,"bush4":1.84}.get(key,1.21))
		camera.reset_physics_interpolation()
		for frame in 20:
			world.stream_at(point)
			await process_frame
		await physics_frame
		var probe:=PhysicsPointQueryParameters2D.new()
		probe.collision_mask=1
		probe.position=point+box.get_center().rotated(prop.angle)
		if prop.solid and root.world_2d.direct_space_state.intersect_point(probe,1).is_empty():
			printerr("FAIL missing yard collider ",key)
			quit(1)
			return
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		shot.resize(640,400,Image.INTERPOLATE_LANCZOS)
		var payload:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.93))
		for offset in range(0,payload.length(),4096):
			print("NATURE ",key," ",payload.substr(offset,4096))
		seen[key]=true
	var ok:=world.failed_chunks.is_empty()
	world.queue_free()
	await process_frame
	if ok:print("YARD PASS ",seen.keys())
	quit(0 if ok else 1)
