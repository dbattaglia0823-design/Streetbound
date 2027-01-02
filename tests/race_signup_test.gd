extends SceneTree
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Definition=preload("res://scripts/world/authored_race_definition.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const Online=preload("res://scripts/network/online_friend_race.gd")
const Nav=preload("res://scripts/world/race_navigation.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(name:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,detail])
	if not ok:failures.append(name)
func place(car:VehicleController2D,point:Vector2,layer:int)->bool:
	car.global_position=point*20;car.linear_velocity=Vector2.ZERO
	if layer==0:return car.reconcile_road_contact(-1,0.0)
	var grade:=Objective.contact(car.surface_provider,point,layer)
	return not grade.is_empty() and car.reconcile_road_contact(int(grade.road),float(grade.height_m))
func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:quit(1);return
	var source:=Session.new()
	check("real_source_loads_three_shared_grid_races",source.load_source("res://tests/fixtures/race-signup.world.json") and source.doc.races.size()==3)
	var original:Dictionary=source.race_at_id("race-0").duplicate(true)
	check("native_move_signup_is_independent_and_undoable",source.set_race_signup("race-0",Vector2(142.63,189.22),-1,5.0) and source.race_at_id("race-0").points==original.points and source.race_at_id("race-0").player_start==original.player_start and source.undo() and source.race_at_id("race-0")==original and source.redo())
	check("native_signup_custom_shape_and_clear",source.set_race_signup_shape("race-0",[[-3,-3],[3,-3],[3,3],[-3,3]]) and source.clear_race_signup("race-0") and not source.race_at_id("race-0").has("signup") and source.undo() and source.race_at_id("race-0").signup.has("shape"))
	var qa_file:="user://streetbound-maps/qa-race-signup-%d.json"%OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(qa_file.get_base_dir()))
	var file:=FileAccess.open(qa_file,FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string(args[0]));file.close()
	set_meta("streetbound_test_drive_archive",qa_file)
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 12:await process_frame
	var world:Node=main.ground
	var car:VehicleController2D=main.vehicle
	car.set_physics_process(false)
	check("real_game_reloads_three_race_controllers",world.initialization_complete and main.extra_races.size()==3,main.extra_races.size())
	var editor:=preload("res://scripts/dev/native_world_editor.gd").new()
	editor.authoring=Session.new();editor.authoring.load_source("res://tests/fixtures/race-signup.world.json");editor.source_ready=true;editor.world=world
	editor.editor_camera=Camera2D.new();editor.editor_camera.zoom=Vector2.ONE*.2;editor.road_selection_layer=-1
	var friend:=Online.new()
	friend.online_world={"world":world}
	for i in main.extra_races.size():
		var race:Node=main.extra_races[i]
		var signup:=Definition.signup_position(race.definition)
		var picked:Dictionary=editor._pick_race_handle(signup*20)
		check("native_hit_picks_distinct_signup_"+str(i),picked.get("id","")==race.definition.id and picked.get("kind","")=="race_signup",picked)
		check("signup_at_correct_grade_"+str(i),place(car,signup,-1))
		var hud:Node=main.authored_map_markers.map_hud
		hud._select_race(race)
		check("actual_atlas_waypoint_targets_signup_"+str(i),hud.waypoints.destination_m==signup and hud.waypoints.destination_layer==-1)
		for other in main.extra_races:check("only_selected_signup_can_stage_"+str(i)+"_"+str(other.definition.id),other.can_stage()==(other==race))
		check("wrong_grade_rejected_"+str(i),place(car,signup,0) and not race.can_stage())
		var route:=Nav.new()
		route.setup(race.preview_course(),false)
		var spec:=Online.authored_event_spec(race.definition,route,world,race.network)
		check("multiplayer_spec_retains_grid_and_signup_"+str(i),not spec.is_empty() and spec.start==Grid.point(Grid.player_slot(race.definition)) and spec.signup==signup and spec.signup_layer==-1,spec.get("signup","none"))
		if not spec.is_empty():friend.race_events[race.definition.id]=spec
		check("real_stage_teleports_to_shared_grid_and_locks_countdown_"+str(i),place(car,signup,-1) and race.start_race() and race.state=="countdown" and car.race_grid_owned_by(race) and car.global_position.distance_to(Grid.point(Grid.player_slot(race.definition))*20)<.1 and car.road_layer==-1)
		if race.state=="countdown":race.quit_race()
	editor.road_selection_layer=0
	check("native_signup_not_selectable_from_surface",editor._pick_race_handle(Vector2(140,188)*20).is_empty())
	editor.editor_camera.free();editor.free()
	for race in main.extra_races:
		var signup:=Definition.signup_position(race.definition)
		check("online_lobby_picks_correct_signup_"+str(race.definition.id),place(car,signup,-1) and friend._nearest_available_event(car)==race.definition.id)
		check("online_admission_configures_actual_grid_"+str(race.definition.id),friend._configure_event(race.definition.id) and friend._near_start(car) and friend.start_m==Grid.point(Grid.player_slot(race.definition)))
		check("online_lobby_rejects_wrong_grade_"+str(race.definition.id),place(car,signup,0) and not friend._near_start(car))
	friend.free();main.queue_free();await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(qa_file))
	remove_meta("streetbound_test_drive_archive")
	print("RACE SIGNUP: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
