extends SceneTree
## Real published-world garage travel with disposable profile; no career writes.
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):quit(1);return
	var testing:bool="testing" in OS.get_cmdline_user_args()
	var chosen:Dictionary=Publication.current() if testing else candidate
	set_meta("streetbound_test_drive_archive",chosen.archive)
	set_meta("streetbound_test_drive_map",chosen.id)
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 40:await process_frame
	var car:VehicleController2D=main.vehicle
	var markers:Node=main.authored_map_markers
	var economy=main.vehicle_ownership
	if testing:
		car.set_physics_process(false)
		car.linear_velocity=Vector2.ZERO
		Grid.teleport(car,Grid.pose(Vector2(300,300),Vector2.RIGHT))
		economy.developer_mode=false
		economy.owned_garages.clear()
		var eligible:Array=[]
		var expected:Array[String]=[]
		var archive:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(chosen.archive)))
		for marker in archive.editor_game_markers:
			var info:Dictionary=marker.get("properties",{})
			if str(marker.type)=="garage" and bool(info.get("enabled",true)) and int(info.get("road_layer",0))==0 and not bool(info.get("garage_requires_purchase",false)) and int(info.get("garage_required_level",1))==1 and str(info.get("required_race","")).is_empty():
				expected.append(str(marker.id))
		for marker in markers.markers:
			if str(marker.type)=="garage" and markers.travel_entitled(marker,false):
				eligible.append(marker)
				var pose:Dictionary=markers.travel_pose(str(marker.id),car)
				check("testing_free_garage_safe_"+str(marker.id),not pose.is_empty(),pose)
		var ids:Array[String]=[]
		for garage in eligible:ids.append(str(garage.id))
		ids.sort();expected.sort()
		check("testing_free_garages_match_actual_authored_entitlements",not expected.is_empty() and ids==expected,[ids,expected])
		if eligible.is_empty():quit(1);return
		markers.open_owned_travel()
		check("testing_picker_lists_all_free_garages",markers.destinations.get_child_count()==expected.size())
		markers._travel_to(str(eligible[0].id))
		check("testing_actual_travel_parked",Rules.contains_interaction(eligible[0],car.global_position/20.0) and not markers.panel.visible)
		print("OWNED GARAGE TRAVEL: ","PASS" if failures==0 else "FAIL")
		quit(0 if failures==0 else 1);return
	var starter:Dictionary=markers.travel_marker("marker-home")
	var paid:Dictionary=markers.travel_marker("marker-performance-garage")
	var unlocked:Dictionary=markers.travel_marker("marker-port-garage")
	economy.developer_mode=false
	economy.owned_garages.clear()
	check("only_default_initially_owned",markers.travel_entitled(starter,false) and not markers.travel_entitled(paid,false) and not markers.travel_entitled(unlocked,false))
	check("guest_canonical_free_only",markers.travel_entitled(starter,true) and not markers.travel_entitled(paid,true) and not markers.travel_entitled(unlocked,true))
	check("invalid_destination_rejected",markers.travel_pose("invented",car).is_empty() and markers.travel_pose("marker-performance-garage",car).is_empty())
	car.linear_velocity=Vector2(2,0)
	check("moving_travel_rejected",not markers.travel_available(car))
	car.linear_velocity=Vector2.ZERO
	main.police_pursuit.wanted_level=1
	check("wanted_travel_rejected",not markers.travel_available(car))
	main.police_pursuit.wanted_level=0
	main.driving_contracts.active={"test":true}
	check("active_contract_travel_rejected",not markers.travel_available(car))
	main.driving_contracts.active={}
	var race:Node=main.extra_races[0]
	var prior:Variant=race.state
	race.state="running"
	check("race_travel_rejected",not markers.travel_available(car))
	race.state=prior
	car.set_physics_process(false)
	car.global_position=Vector2(1800,1500)*20
	car.linear_velocity=Vector2.ZERO
	var original_pose:=car.global_transform
	var spawn:=car.spawn_transform
	var balance:Variant=economy.balance
	var charge:=car.nitrous_fuel_seconds
	var damage:=car.damage_drive_fraction
	var pose:Dictionary=markers.travel_pose("marker-home",car)
	check("starter_has_safe_parking_pose",not pose.is_empty(),pose)
	var shortcut:=InputEventAction.new()
	shortcut.action="reset";shortcut.pressed=true
	markers._unhandled_input(shortcut)
	check("menu_opens_and_shows_only_starter",markers.panel.visible and markers.destinations.get_child_count()==1,markers.destinations.get_child_count())
	if not OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").is_empty():
		for i in 6:await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").path_join("Streetbound_Owned_Garage_Travel.png"))
	markers._travel_to("marker-performance-garage")
	check("remote_unowned_click_does_not_move",car.global_transform==original_pose and markers.panel.visible)
	markers._travel_to("marker-home")
	check("travel_matches_real_marker_and_parked",Rules.contains_interaction(starter,car.global_position/20.0) and car.linear_velocity==Vector2.ZERO and not markers.panel.visible and not car.garage_ghost,car.global_position/20.0)
	check("no_resource_or_recovery_spawn_mutation",economy.balance==balance and car.spawn_transform==spawn and car.nitrous_fuel_seconds==charge and car.damage_drive_fraction==damage)
	check("actual_workshop_remains_available",main.authored_map_markers.nearby_garage_for(car).get("id","")=="marker-home" and main.pause_menu.garage_access_allowed())
	markers.open_owned_travel()
	check("cooldown_blocks_repeat",not markers.panel.visible)
	# Buy with the real ownership API in this disposable non-persisting career.
	economy.player_xp=preload("res://scripts/vehicle/race_progression.gd").player_threshold(8)
	economy.balance=50000
	check("actual_paid_garages_purchased",economy.purchase_garage(markers.world_id,paid)=="purchased" and economy.purchase_garage(markers.world_id,unlocked)=="purchased")
	check("guest_paid_still_rejected_when_host_all_owned",not markers.travel_entitled(paid,true))
	check("host_owned_paid_has_safe_destination",not markers.travel_pose("marker-performance-garage",car).is_empty(),markers.travel_pose("marker-performance-garage",car))
	check("host_owned_freight_has_safe_destination",not markers.travel_pose("marker-port-garage",car).is_empty(),markers.travel_pose("marker-port-garage",car))
	markers._travel_last_at=-10000
	markers.open_owned_travel()
	check("paid_owned_picker_now_three",markers.destinations.get_child_count()==3)
	if not OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").is_empty():
		for i in 6:await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").path_join("Streetbound_Three_Owned_Garages.png"))
	markers._travel_to("marker-performance-garage")
	check("actual_paid_travel_parked",Rules.contains_interaction(paid,car.global_position/20.0) and not markers.panel.visible and main.pause_menu.garage_access_allowed())
	# A canonical but unsafe fixture location cannot be selected for a jump.
	var unsafe:=starter.duplicate(true)
	unsafe.id="unsafe-garage";unsafe.x=1;unsafe.y=1
	markers.markers.append(unsafe)
	check("unsafe_map_edge_rejected",markers.travel_pose("unsafe-garage",car).is_empty())
	print("OWNED GARAGE TRAVEL: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
