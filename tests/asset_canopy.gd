extends SceneTree
## Inspect the production Morrow Coast chunks without selecting or publishing a map.
const Art=preload("res://scripts/world/coast_art.gd")

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var world:=MorrowCoast.new()
	root.add_child(world)
	var camera:=Camera2D.new()
	root.add_child(camera)
	camera.make_current()
	var seen:Dictionary={}
	for prop in world.data.props:
		if prop.kind!="pine" or prop.has("asset_path"):continue
		var slot:=int(prop.seed)%2
		if seen.has(slot) or float(prop.get("radius",0.0))<=0:continue
		var image:=Art.sprite_for_prop(prop)
		if image==null:continue
		var point:=Vector2(prop.p[0],prop.p[1])*20.0
		camera.position=point
		camera.zoom=Vector2.ONE*2.6
		camera.reset_physics_interpolation()
		for frame in 26:
			world.stream_at(point)
			await process_frame
		await physics_frame
		var probe:=PhysicsPointQueryParameters2D.new()
		probe.collision_mask=1
		probe.position=point
		var hits:=root.world_2d.direct_space_state.intersect_point(probe,1)
		if prop.solid and hits.is_empty():
			printerr("FAIL missing pine trunk ",point)
			quit(1)
			return
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		shot.resize(800,500,Image.INTERPOLATE_LANCZOS)
		var payload:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.9))
		var key:="tree_0"+str(slot+1)
		for offset in range(0,payload.length(),4096):
			print("NATURE ",key," ",payload.substr(offset,4096))
		print("TRUNK ",key," ",image.resource_path," ",prop.p," ",prop.radius," ",hits.size())
		seen[slot]=true
		if seen.size()==2:break
	var ok:=seen.size()==2 and world.failed_chunks.is_empty()
	world.queue_free()
	await process_frame
	if ok:print("CANOPY PASS")
	quit(0 if ok else 1)
