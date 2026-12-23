extends SceneTree
## Real published world and normal vehicle physics. No position correction
## during either crossing: full surface -> ramp -> tunnel -> ramp -> surface.
const Publication=preload("res://scripts/world/world_publication.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Objectives=preload("res://scripts/world/objective_road_layer.gd")
const VehicleScene=preload("res://scenes/vehicle.tscn")
const Camera=preload("res://scripts/camera/driving_camera.gd")
var failures:=0

func _initialize() -> void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="") -> void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1

func _drive(world:Node,car:VehicleController2D,target_x:float,eastward:bool) -> Dictionary:
	var last:=car.elevation_m
	var max_delta:=0.0
	var min_height:=0.0
	var saw_open:=false
	var saw_covered:=false
	var covered_collision:=false
	var cover_art:=false
	var visited:Dictionary={}
	car.linear_velocity=Vector2.ZERO
	car.rotation=PI*.5 if eastward else -PI*.5
	car.command=Vector4(1,0,0,0)
	for i in range(5200):
		await physics_frame
		max_delta=maxf(max_delta,absf(car.elevation_m-last))
		last=car.elevation_m
		min_height=minf(min_height,last)
		var road_id:=car.road_contact_id()
		if road_id>=0:
			visited[str(world.data.roads[road_id].name)]=true
			var road:Dictionary=world.data.roads[road_id]
			if car.road_layer==-1 and Elevation.is_open_cut(road) and world.viewed_road_layer==0:
				saw_open=true
			elif car.road_layer==-1 and not Elevation.is_open_cut(road) and world.viewed_road_layer==-1:
				saw_covered=true
				covered_collision=covered_collision or (car.collision_mask==Elevation.collision_bits(1,-6.0) and not car.can_reach_ground_marker())
				if is_instance_valid(world.underground_backdrop) and world.underground_backdrop.visible:
					var cell:=Vector2i((car.global_position/20.0/world.chunk_m).floor())
					var chunk:Node=world.chunks.get(cell)
					if is_instance_valid(chunk):
						var layers:Dictionary={}
						for node in chunk.tunnel_art:
							if node.visible and node.z_index>world.underground_backdrop.z_index:
								layers[int(node.render_stage)]=true
						cover_art=cover_art or (layers.has(0) and layers.has(1) and layers.has(2) and layers.has(3))
		var x:=car.global_position.x/20.0
		if (x>=target_x if eastward else x<=target_x) and car.can_reach_ground_marker():
			car.command=Vector4.ZERO
			car.linear_velocity=Vector2.ZERO
			await process_frame
			break
	return {"x":car.global_position.x/20.0,"y":car.global_position.y/20.0,"layer":car.road_layer,
		"height":car.elevation_m,"min_height":min_height,"max_delta":max_delta,"saw_open":saw_open,"saw_covered":saw_covered,
		"cover_art":cover_art,"collision":covered_collision,"visited":visited,"view_layer":world.viewed_road_layer,
		"backdrop_hidden":not is_instance_valid(world.underground_backdrop) or not world.underground_backdrop.visible}

func _run() -> void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	var world:Node=Coast.new()
	world.archive_override_path=str(candidate.archive)
	root.add_child(world)
	check("production_world_loaded",world.initialization_complete and world.has_road_elevation and world.data.editor_world_id==candidate.id)
	if not world.initialization_complete:quit(1);return
	check("both_portals_and_open_excavations",world.tunnel_portals.size()==2 and world.data.terrain_cuts.size()==2,world.tunnel_portals)
	var car:VehicleController2D=VehicleScene.instantiate()
	car.position=Vector2(2130,720)*20
	car.rotation=PI*.5
	car.external_input=true
	car.surface_provider=world
	root.add_child(car)
	world.vehicle=car
	world.stream_at(car.global_position)
	for i in 5:await process_frame
	# Ground crossing shares XY with the tunnel, with independent surface
	# pavement and a six-metre separation. No surface attach in mid-tunnel.
	check("ground_and_tunnel_crossing_are_separate",world.surface_at(Vector2(2350,720)*20).name=="ASPHALT" and
		world.elevation_at(Vector2(2350,720)*20,-1,0.0).is_empty() and Objectives.supported(world,Vector2(2350,720),-1))
	var east:=await _drive(world,car,2793.0,true)
	print("EASTBOUND TRACE ",east)
	check("eastbound_continuous_physical_descent_and_exit",float(east.x)>=2793 and int(east.layer)==0 and float(east.min_height)<-5.95 and float(east.max_delta)<.25,east.visited)
	check("eastbound_all_three_physical_sections",east.visited.has("Blackline West Portal Ramp") and east.visited.has("Blackline Through Tunnel") and east.visited.has("Blackline East Portal Ramp"))
	check("open_cut_then_covered_wall_lights_then_ground",east.saw_open and east.saw_covered and east.cover_art and east.collision and east.backdrop_hidden and east.view_layer==0)
	var west:=await _drive(world,car,2135.0,false)
	print("WESTBOUND TRACE ",west)
	check("westbound_continuous_physical_descent_and_exit",float(west.x)<=2135 and int(west.layer)==0 and float(west.min_height)<-5.95 and float(west.max_delta)<.25,west.visited)
	check("westbound_all_three_physical_sections",west.visited.has("Blackline West Portal Ramp") and west.visited.has("Blackline Through Tunnel") and west.visited.has("Blackline East Portal Ramp"))
	check("westbound_open_cut_then_covered_and_ground",west.saw_open and west.saw_covered and west.cover_art and west.collision and west.backdrop_hidden and west.view_layer==0)
	check("camera_magnifies_covered_pavement",Camera.tunnel_zoom_for(.5,-6.0)>Camera.tunnel_zoom_for(.5,0.0))
	check("no_failed_streaming_chunks",world.failed_chunks.is_empty())
	car.queue_free();world.queue_free()
	await process_frame
	print("HAVEN REACH TUNNEL DRIVE: %s"%["PASS" if failures==0 else "FAIL (%d)"%failures])
	quit(0 if failures==0 else 1)
