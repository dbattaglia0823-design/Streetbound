extends SceneTree
## Real GPU proof of the expanded Blackline district, both covered grades
## and the multi-tier contract UI. Uses isolated progression only.
const Publication=preload("res://scripts/world/world_publication.gd")
const RaceGrid=preload("res://scripts/world/race_start_grid.gd")
const Objectives=preload("res://scripts/world/objective_road_layer.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
var game:Node
var car:VehicleController2D
var camera:Camera2D
var folder:=""

func _initialize()->void:call_deferred("_run")

func _at(at:Vector2,rotation:float,road_id:int=-1,height_m:float=0.0,zoom:float=.42) -> void:
	car.global_position=at*20.0
	car.rotation=rotation
	car.linear_velocity=Vector2.ZERO
	if not car.reconcile_road_contact(road_id,height_m):
		printerr("FAIL capture contact ",at," ",road_id," ",height_m);quit(1);return
	car.reset_physics_interpolation()
	camera.global_position=car.global_position
	camera.zoom=Vector2.ONE*zoom
	camera.reset_physics_interpolation()
	camera.force_update_scroll()
	game.ground.stream_at(car.global_position)
	for i in 25:await process_frame

func _capture(label:String) -> void:
	await RenderingServer.frame_post_draw
	var image:=root.get_texture().get_image()
	if image.is_empty() or image.save_png(folder.path_join(label+".png"))!=OK:
		printerr("FAIL image ",label);quit(1);return
	print("CAPTURE ",label," ",image.get_size()," layer=",car.road_layer," view=",game.ground.viewed_road_layer)

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	folder=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if profile.is_empty() or folder.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile and capture folder required");quit(1);return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):quit(1);return
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 35:await process_frame
	car=game.vehicle
	car.set_physics_process(false)
	for child in game.get_children():
		if child is Camera2D:camera=child
	if not is_instance_valid(camera):quit(1);return
	camera.set_physics_process(false);camera.set_process(false)
	await _at(Vector2(2225,720),PI*.5,45,-6.0*65.0/110.0,.43)
	await _capture("01_blackline_portal")
	await _at(Vector2(2460,720),PI*.5,46,-6.0,.52)
	await _capture("02_blackline_tunnel")
	# Genuine game race stage with actual player + three authored AI slots.
	game.vehicle_ownership.player_xp=100000
	game.vehicle_ownership.car_xp[game.vehicle_ownership.active_id]=100000
	game.vehicle_ownership.underground_reputation=250
	var race:Node
	for candidate_race in game.extra_races:
		if str(candidate_race.definition.id)=="race-hr-blackline-cup":race=candidate_race;break
	if not is_instance_valid(race):quit(1);return
	var slot:=RaceGrid.player_slot(race.definition)
	var at:=RaceGrid.point(slot)
	var contact:=Objectives.contact(game.ground,at,-1)
	await _at(at,RaceGrid.angle(slot),int(contact.road),-6.0,.42)
	if not race.start_race():printerr(race.result);quit(1);return
	for i in 4:await process_frame
	await _capture("03_blackline_cup_grid")
	race.quit_race()
	await _at(Vector2(2680,873.78),PI,56,-6.0,.35)
	await _capture("04_blackline_circuit_curve")
	await _at(Vector2(2735,720),PI*.5,47,-3.0,.43)
	await _capture("05_blackline_east_exit")
	var markers:Dictionary={}
	for marker in game.authored_map_markers.markers:markers[str(marker.id)]=marker
	var fixer:Dictionary=markers["marker-campaign-robbery-contact"]
	await _at(Vector2(fixer.x,fixer.y),PI*.5,-1,0,.32)
	await _capture("06_blackline_fixer_location")
	game.authored_map_markers._open_contact(fixer)
	for i in 8:await process_frame
	await _capture("07_blackline_contract_board")
	game.authored_map_markers.contact_screen.close_screen()
	# Real job selection and arrival open the in-game robbery popup: no
	# payout awarded, no player data mutated on disk.
	var offer:Dictionary=fixer.properties.offers[0]
	if car.config.seating_capacity<2 or car.config.cargo_capacity_kg<25:
		Catalog.select(car,Catalog.find_by_id("ford-focus"))
	var result:Dictionary=game.driving_contracts.try_start_offer(fixer,offer)
	if result.get("result","")!="started":printerr(result);quit(1);return
	var target:Dictionary=game.driving_contracts.robbery_target
	await _at(Vector2(target.x,target.y),PI*.5,-1,0,.34)
	# Physics may already have opened the popup during the wait.
	if game.driving_contracts.stage!="minigame":game.driving_contracts._physics_process(1.0/120.0)
	for i in 4:await process_frame
	await _capture("08_actual_store_robbery_minigame")
	game.driving_contracts.abandon()
	await _at(Vector2(2600,1030),PI*.5,-1,0,.36)
	await _capture("09_blackline_warehouse_target")
	await _at(Vector2(1010,1150),PI*.5,-1,0,.36)
	await _capture("10_exchange_bank_target")
	for child in game.get_children():
		if child.get_script()==load("res://scripts/world/world_map_hud.gd"):
			child.large=true;child.full_view.fit_region()
			for i in 12:await process_frame
			await _capture("00_haven_reach_blackline_atlas")
			child.full_view.focus_on(Vector2(2450,850),child.full_view.fit_scale*2.5)
			for i in 10:await process_frame
			await _capture("11_blackline_atlas_detail")
			child.large=false
	print("HAVEN REACH BLACKLINE CAPTURE: PASS")
	quit()
