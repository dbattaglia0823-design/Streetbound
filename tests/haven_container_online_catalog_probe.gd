extends SceneTree
## Actual online host director registers the same immutable candidate's new
## ground-layer drift event. No guest race completion or payout is asserted.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Director=preload("res://scripts/network/online_friend_race.gd")
const EVENT_ID="race-hr-container-drift"
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("HAVEN CONTAINER ONLINE CATALOG: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var expected:String=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	var actual:String=OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower()
	if not check("isolated_profile_required",not expected.is_empty() and actual.begins_with(expected+"/")):finish();return
	if not check("candidate_only",Publication.current().id=="haven-reach.world.json",Publication.current().archive):finish();return
	var args:=OS.get_cmdline_user_args()
	var port:=int(args[0]) if not args.is_empty() else 28726
	var session:Node=root.get_node("OnlineSession")
	if not check("real_online_host_starts",session.host_session("Container Drift Host",port)):finish();return
	check("verified_full_archive_SHA256",Publication.same_network_identity(session.world_identity,Publication.network_identity()))
	if not check("actual_main_scene_launch",change_scene_to_file("res://scenes/main.tscn")==OK):finish();return
	for i in 900:
		if current_scene!=null and current_scene.get("online_world")!=null:break
		await create_timer(.05).timeout
	if not check("online_world_loaded",current_scene!=null and current_scene.get("online_world")!=null):finish();return
	var game:Node=current_scene
	var race:Node=game.online_world.friend_race
	if not check("actual_online_director_catalog_contains_drift",race.race_events.has(EVENT_ID)):finish();return
	var event:Dictionary=race.race_events[EVENT_ID]
	var settings:Dictionary=event.reward_settings
	check("ground_drift_event_identity",event.kind=="circuit" and int(event.road_layer)==0 and int(event.laps)==2 and settings.competition=="drift" and int(settings.drift_goal)==700 and int(event.race_heat)==0)
	check("online_progress_has_checkpoint_gates",event.gates.size()>=8,event.gates.size())
	var poses:Array[Dictionary]=[]
	var valid:bool=true
	var details:Array=[]
	for i in 4:
		var pose:Dictionary=Director.authored_grid_pose(event.grid,i)
		# Nonzero-layer supported_grid_contact deliberately returns no
		# ground contact; use actual ground pavement at the entire envelope.
		var center:Vector2=Grid.point(pose)
		var heading:Vector2=Vector2.UP.rotated(Grid.angle(pose))
		valid=valid and str(game.ground.surface_at(center*20).name)=="ASPHALT"
		for along in [-3.558,3.558]:
			for across in [-1.452,1.452]:
				var corner:Vector2=center+heading*float(along)+heading.orthogonal()*float(across)
				valid=valid and str(game.ground.surface_at(corner*20).name)=="ASPHALT"
		for prior in poses:valid=valid and Grid.separated(prior,pose) and Grid.point(prior).distance_to(center)>=7.716
		poses.append(pose)
		details.append(pose)
	check("four_generated_nonoverlapping_ground_paved_grid_slots",valid,details)
	check("authored_local_race_not_running_online",game.extra_races.all(func(r):return not r.is_physics_processing()))
	finish()
