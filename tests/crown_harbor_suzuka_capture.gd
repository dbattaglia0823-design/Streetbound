extends SceneTree
## Opt-in real rendered map and grade-separated east-crossing proof.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var game:Node
var car:VehicleController2D
var camera:Camera2D
var folder:String
func _initialize()->void:call_deferred("_run")
func capture(name:String)->bool:
	for i in 15:await process_frame
	await RenderingServer.frame_post_draw
	var image:=root.get_texture().get_image()
	if image.is_empty() or image.save_png(folder.path_join(name+".png"))!=OK:return false
	print("CAPTURE ",name," ",image.get_size()," grade ",car.road_layer," height ",car.elevation_m);return true
func place(at:Vector2,heading:Vector2,grade_id:int,height:float,zoom:float)->bool:
	Grid.teleport(car,Grid.pose(at,heading));game.ground.stream_at(car.global_position)
	if not car.reconcile_road_contact(grade_id,height):return false
	camera.zoom=Vector2.ONE*zoom;camera.global_position=at*20;camera.reset_physics_interpolation();camera.force_update_scroll()
	for i in 18:await process_frame
	return true
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower();folder=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or folder.is_empty() or DisplayServer.get_name()=="headless":quit(1);return
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json")))
	if not candidate.get("published",false):quit(1);return
	var original:=FileAccess.get_sha256(Publication.MANIFEST)
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game)
	for i in 35:await process_frame
	if not game.ground.initialization_complete:quit(1);return
	game.vehicle_ownership.persist_enabled=false;game.living_world.persist=false;game.living_world.seconds=43200;game.living_world._refresh();game.living_world.set_process(false);game.ground.set_rain_intensity(0)
	var traffic:Node=game.ground.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car=game.vehicle;car.set_physics_process(false)
	for node in game.get_children():
		if node is Camera2D:camera=node;break
	if not is_instance_valid(camera):quit(1);return
	camera.set_physics_process(false);camera.set_process(false)
	var grade_id:=-1
	for i in game.ground.data.roads.size():
		if str(game.ground.data.roads[i].name)=="Eastern Circuit: figure-eight overpass":grade_id=i;break
	if grade_id<0:quit(1);return
	if not await place(Vector2(3095,1400),Vector2.RIGHT,grade_id,6.0,.43):quit(1);return
	if not await capture("01_east_figure_eight_overpass"):quit(1);return
	if not await place(Vector2(3095,1400),Vector2.UP,-1,0.0,.43):quit(1);return
	if not await capture("02_east_figure_eight_ground"):quit(1);return
	var race:Node
	for item in game.extra_races:
		if str(item.definition.id)=="race-ch-east-figure-eight":race=item;break
	if not is_instance_valid(race):quit(1);return
	var wallet:VehicleOwnership=game.vehicle_ownership;wallet.player_xp=100000;wallet.car_xp[wallet.active_id]=100000
	var slot:=Grid.player_slot(race.definition);var at:=Grid.point(slot)
	if not await place(at,Vector2.UP.rotated(Grid.angle(slot)),-1,0.0,.28):quit(1);return
	if not race.start_race():printerr("race staging failed ",race.result);quit(1);return
	if not await capture("03_east_figure_eight_start_grid"):quit(1);return
	race.quit_race()
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	if not is_instance_valid(hud):quit(1);return
	hud.large=true;hud.full_view.fit_region()
	if not await capture("04_full_crown_atlas"):quit(1);return
	hud.full_view.focus_on(Vector2(3255,1310),hud.full_view.fit_scale*2.9)
	if not await capture("05_east_circuit_atlas_detail"):quit(1);return
	print("SUZUKA RENDER CAPTURE: PASS")
	quit(0 if FileAccess.get_sha256(Publication.MANIFEST)==original else 1)
