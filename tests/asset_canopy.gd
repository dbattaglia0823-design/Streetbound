extends SceneTree
## Inspect deterministic procedural props through the real streamed renderer.
const Art=preload("res://scripts/world/coast_art.gd")
const Fixture=preload("res://tests/fixtures/art_review_fixture.gd")

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var world:=Fixture.open_world(root)
	if world==null:quit(1);return
	var camera:=Camera2D.new()
	root.add_child(camera)
	camera.make_current()
	var seen:Dictionary={}
	for prop in world.data.props:
		if prop.kind not in ["pine","rock","lamp","tree","planter","garden"] or prop.has("asset_path"):continue
		var slot:=int(prop.seed)%2 if prop.kind=="pine" else (2 if prop.kind=="rock" else 3)
		if prop.kind=="tree":
			if Art.generated_canopy(prop)==null:continue
			slot=4
		if prop.kind=="planter":slot=5
		if prop.kind=="garden":slot=6
		if seen.has(slot):continue
		var image:=Art.sprite_for_prop(prop)
		var key:="tree_0"+str(slot+1) if slot<2 else str(prop.kind)
		if slot==4:key="laurel"
		if slot>=2 and slot!=4:image=preload("res://scripts/visual/skyline_assets.gd").drawable(key)
		if preload("res://scripts/visual/skyline_assets.gd").active(key)!=(image!=null and image.resource_path.begins_with("res://assets/Skyline/")):
			printerr("FAIL route ",key)
			quit(1)
			return
		var point:=Vector2(prop.p[0],prop.p[1])*20.0
		camera.position=point
		camera.zoom=Vector2.ONE*[2.6,2.6,3.2,6.0,3.0,6.0,4.1][slot]
		camera.reset_physics_interpolation()
		for frame in 26:
			world.stream_at(point)
			await process_frame
		await physics_frame
		var probe:=PhysicsPointQueryParameters2D.new()
		probe.collision_mask=1
		probe.position=point
		var hits:=root.world_2d.direct_space_state.intersect_point(probe,16)
		var matched:=false
		for hit in hits:
			var body:=hit.collider as CollisionObject2D
			if not is_instance_valid(body):continue
			var node:=body.shape_owner_get_owner(body.shape_find_owner(hit.shape)) as CollisionShape2D
			if node==null or not node.global_position.is_equal_approx(point):continue
			if (slot<2 or slot==4) and node.shape is CircleShape2D:
				matched=is_equal_approx((node.shape as CircleShape2D).radius,float(prop.radius)*20.0)
			if slot==2 and node.shape is RectangleShape2D:
				matched=(node.shape as RectangleShape2D).size.is_equal_approx(Vector2(prop.size[0],prop.size[1])*20.0)
			if matched:break
		if (prop.solid and not matched) or (slot==3 and not hits.is_empty()):
			printerr("FAIL missing solid ",point)
			quit(1)
			return
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		shot.resize(800,500,Image.INTERPOLATE_LANCZOS)
		var payload:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.9))
		for offset in range(0,payload.length(),4096):
			print("NATURE ",key," ",payload.substr(offset,4096))
		print("TRUNK ",key," ",prop.p," ",prop.get("radius",0)," ",hits.size())
		seen[slot]=true
		if seen.size()==7:break
	var parked:Dictionary={}
	var placements:=0
	for prop in world.data.props:
		if prop.kind!="parked_car":continue
		var id:=posmod(int(prop.seed),10)
		if id not in [6,8,9]:continue
		placements+=1
		var key:="traffic-%02d" % id
		var art:=preload("res://scripts/world/coast_scenery.gd").parked_art_for(int(prop.seed))
		var size:=Vector2(prop.size[0],prop.size[1])*20.0
		var source:Vector2=art.source_aspect
		var fitted:=source*minf(size.x/source.x,size.y/source.y)
		var point:=Vector2(prop.p[0],prop.p[1])*20.0
		if preload("res://scripts/visual/skyline_assets.gd").active(key)!=(art.texture.resource_path=="res://assets/Skyline/"+key+".webp"):
			printerr("FAIL parked ",key)
			quit(1)
			return
		print("PARKED ",key," ",point," ",prop.angle," ",size," ",fitted," ",prop.solid)
		if parked.has(id):continue
		camera.position=point
		camera.zoom=Vector2.ONE*4.0
		camera.reset_physics_interpolation()
		for frame in 23:
			world.stream_at(point)
			await process_frame
		await physics_frame
		var probe:=PhysicsPointQueryParameters2D.new()
		probe.collision_mask=1
		probe.position=point
		if prop.solid and root.world_2d.direct_space_state.intersect_point(probe,1).is_empty():
			printerr("FAIL parked collider ",key)
			quit(1)
			return
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		shot.resize(640,400,Image.INTERPOLATE_LANCZOS)
		var payload:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.91))
		for offset in range(0,payload.length(),4096):
			print("NATURE ",key,"-parked ",payload.substr(offset,4096))
		parked[id]=true
	var ok:=placements==8 and parked.size()==3 and seen.size()==7 and world.failed_chunks.is_empty()
	world.queue_free()
	await process_frame
	if ok:print("CANOPY PASS")
	quit(0 if ok else 1)
