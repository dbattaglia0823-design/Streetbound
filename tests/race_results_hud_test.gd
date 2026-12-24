extends SceneTree
## Real game scene and actual wallet settlement; only race completion inputs
## are deterministically arranged, as in the existing authored-AI regression.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Results=preload("res://scripts/ui/race_results_hud.gd")
var game:Node
var hud:Node
var wallet:VehicleOwnership
var car:VehicleController2D
var failures:Array[String]=[]
var capture_dir:String
func _initialize()->void:call_deferred("run")
func check(name:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,detail]);if not ok:failures.append(name)
	return ok
func frames(n:=5)->void:
	for i in n:await process_frame
	await physics_frame
func snapshot()->Dictionary:return Results.snapshot(wallet,wallet.active_id)
func deltas_match(before:Dictionary)->bool:
	var after:=snapshot()
	return [hud.current.cash,hud.current.player_xp,hud.current.car_xp]==[int(after.cash)-int(before.cash),int(after.player_xp)-int(before.player_xp),int(after.car_xp)-int(before.car_xp)]
func setup()->void:
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(20)
	hud=game.race_results_hud;wallet=game.vehicle_ownership;wallet.persist_enabled=false;car=game.vehicle;car.set_physics_process(false)
	var flow:Node=game.ground.get_node("AmbientTraffic");flow.enabled=false;flow.clear_traffic();game.police_pursuit.set_physics_process(false)
	wallet.player_xp=100000;wallet.car_xp[wallet.active_id]=10000;wallet.underground_reputation=1000
	for r in game.extra_races:r.set_physics_process(false)
func stage(race:Node)->bool:
	if race.state=="results":race._physics_process(10.0)
	Grid.teleport(car,Grid.pose(race.start_m,race.heading));game.ground.stream_at(car.global_position);await frames()
	if not race.start_race():return false
	race._physics_process(3.1);return race.state=="running"
func capture(name:String)->void:
	if capture_dir.is_empty():return
	await RenderingServer.frame_post_draw
	var image:=root.get_texture().get_image()
	check("native_capture_"+name,not image.is_empty() and image.save_png(capture_dir.path_join(name+".png"))==OK)
func activity_notice_clear()->bool:
	if not is_instance_valid(game._notice_layer) or game._notice_layer.get_child_count()==0:return false
	var notice:Label=game._notice_layer.get_child(0)
	return "HEAT 2 ESCAPE" in notice.text and notice.get_global_rect().position.y>=hud.panel.get_global_rect().end.y and notice.get_global_rect().size.y>0 and notice.get_global_rect().end.y<root.get_visible_rect().size.y
func layout_check(width:int,height:int)->void:
	if DisplayServer.get_name()!="headless":root.size=Vector2i(width,height);await frames(7)
	hud._layout();var rect:Rect2=hud.panel.get_global_rect();var screen:=root.get_visible_rect().size
	check("compact_top_center_receipt_%d"%width,rect.position.x>=0 and rect.end.x<=screen.x and absf(rect.get_center().x-screen.x*.5)<2 and rect.position.y>=60 and rect.end.y<screen.y*.5 and rect.size.x<=475 and rect.size.y<185,[screen,rect])
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower();capture_dir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	await setup()
	if not check("single_actual_game_race_results_HUD",is_instance_valid(hud) and get_nodes_in_group("streetbound_race_results").size()==1 and not hud.panel.visible):quit(1);return
	var race:Node=game.extra_races[0]
	if not check("real_authored_grid_loss_stages",await stage(race)):quit(1);return
	var before:=snapshot();race.elapsed=14.0;race.rival_progress[0].finished=12.0;race._complete_course();race._refresh()
	check("actual_SP_defeat_P2_no_unearned_prizes",hud.current.phase=="final" and hud.current.outcome=="DEFEAT" and hud.current.place==2 and not hud.current.settled and deltas_match(before) and hud.current.part.is_empty() and hud.loot_name.text=="NO PART EARNED" and "NO REWARDS" in hud.detail.text,hud.current)
	check("no_duplicate_bottom_results_panel",not race.status_strip.panel.visible)
	await capture("Race_Results_Defeat")
	if not check("real_authored_grid_win_stages",await stage(race)):quit(1);return
	wallet.player_xp=Progress.PLAYER_XP_STORAGE_CAP-3;wallet.car_xp[wallet.active_id]=Progress.CAR_XP_STORAGE_CAP-2
	before=snapshot();var old_loot:Variant=game._loot_panel;var old_notice:Variant=game._notice_layer
	var inventory_before:=wallet.upgrade_inventory.size()+wallet.inbox.count
	race.elapsed=14.0;race.rival_progress[0].finished=-1.0;race._complete_course();race._refresh()
	var receipt:Dictionary=hud.current.duplicate(true)
	check("actual_SP_win_P1_receipt_matches_wallet_capped_delta",receipt.outcome=="VICTORY" and receipt.place==1 and receipt.settled and deltas_match(before) and receipt.cash>0 and receipt.player_xp==3 and receipt.car_xp==2,receipt)
	var part:Dictionary=receipt.part
	check("actual_resolved_part_art_rarity_and_stat",not part.is_empty() and part.get("rolled",false) and not str(part.get("item_uid","")).is_empty() and wallet.upgrade_inventory.size()+wallet.inbox.count==inventory_before+1 and hud.artwork.texture!=null and str(part.name) in hud.loot_name.text and str(part.rarity).to_upper() in hud.loot_name.text and hud.loot_stat.text in Parts.summary(part),[part,hud.loot_stat.text])
	check("race_only_legacy_loot_and_notice_not_duplicated",game._loot_panel==old_loot and game._notice_layer==old_notice)
	var deadline:int=hud._deadline
	check("five_second_monotonic_duration",deadline-Time.get_ticks_msec()<=5000 and deadline-Time.get_ticks_msec()>4500,deadline-Time.get_ticks_msec())
	check("same_receipt_or_stale_pending_never_reopens",not hud.present(receipt.run,"final",race.race_title,"VICTORY",1,{"result":"completed"}) and not hud.present(receipt.run,"pending",race.race_title,"FINISH VERIFIED",1) and hud._deadline==deadline)
	# A genuine separately confirmed career escape award while the race
	# receipt is visible. Neither earning nor notice is part of race cash.
	var escape_before:=wallet.balance
	check("separate_confirmed_escape_activity",game.police_pursuit.start_pursuit(2))
	game.police_pursuit._confirm_clean_escape();await frames(3)
	check("separate_escape_award_does_not_change_race_receipt",wallet.balance-escape_before==1800 and hud.current.cash==receipt.cash and hud.current.player_xp==receipt.player_xp)
	check("separate_activity_notice_below_actual_receipt",activity_notice_clear(),game._notice_layer.get_child(0).get_global_rect() if is_instance_valid(game._notice_layer) else "absent")
	if not capture_dir.is_empty():
		await layout_check(1440,900);await capture("Race_Results_Win_1440x900")
		await layout_check(960,600);check("compact_separate_activity_notice_readable_and_clear",activity_notice_clear());await capture("Race_Results_Win_960x600")
		root.size=Vector2i(1440,900);await frames(7)
	else:await layout_check(1440,900)
	hud._update_visibility(deadline-1);check("visible_until_exact_deadline",hud.panel.visible)
	hud._update_visibility(deadline);check("fully_hidden_at_five_seconds",not hud.panel.visible and not hud.is_processing())
	check("one_shot_timeout_dedup",not hud.present(receipt.run,"final",race.race_title,"VICTORY",1) and not hud.panel.visible)
	# Existing non-race notification from real resolved art remains available.
	game._show_loot([part],0,0);check("nonrace_part_popup_unaffected",is_instance_valid(game._loot_panel) and game._loot_panel.name=="EventDrops")
	if is_instance_valid(game._loot_timer):game._loot_timer.kill()
	if is_instance_valid(game._loot_panel):game._loot_panel.queue_free()
	# Actual engine cancellation uses the normal director API.
	var circuit:Node=game.extra_races[1]
	if not check("genuine_circuit_stages_for_DNF",await stage(circuit)):quit(1);return
	before=snapshot();circuit.quit_race()
	check("actual_forfeit_DNF_no_rewards",hud.current.outcome=="FORFEIT" and not hud.current.settled and deltas_match(before) and hud.current.part.is_empty())
	# No authored elimination course in Testing. Change its real circuit's
	# mode only in this isolated fixture, exercising the same cut award API.
	circuit.definition=circuit.definition.duplicate(true);circuit.definition.competition="elimination";circuit.definition.cut_seconds=30;circuit.definition.repeatable=true
	if not check("elimination_mode_stages",await stage(circuit)):quit(1);return
	before=snapshot();circuit.elapsed=31.0;circuit.cut_place=2;circuit._complete_course()
	check("elimination_actual_second_place_consolation_receipt",hud.current.outcome=="ELIMINATED" and hud.current.place==2 and hud.current.settled and deltas_match(before),hud.current)
	# Use two real authored Crown solo events without changing active map.
	game.queue_free();await frames(8)
	var candidate:=Pub.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json")))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	await setup()
	var trial:Node;var drift:Node
	for row in game.extra_races:
		if row.definition.id=="race-ch-west-tour":trial=row
		if row.definition.id=="race-ch-container-drift":drift=row
	if not check("real_Crown_solo_time_trial",is_instance_valid(trial) and await stage(trial)):quit(1);return
	before=snapshot();trial.elapsed=65.0;trial._complete_course()
	check("solo_time_trial_accurate_no_fake_rank",hud.current.outcome=="TIME TRIAL COMPLETE" and hud.current.place==0 and hud.current.settled and deltas_match(before),hud.current)
	if not check("real_Crown_drift",is_instance_valid(drift) and await stage(drift)):quit(1);return
	before=snapshot();drift.elapsed=45.0;drift.drift.total=float(drift.definition.drift_goal)-1;drift._complete_course()
	check("drift_target_missed_no_rewards",hud.current.outcome=="TARGET MISSED" and not hud.current.settled and deltas_match(before),hud.current)
	if not check("real_drift_restart",await stage(drift)):quit(1);return
	before=snapshot();drift.elapsed=45.0;drift.drift.total=float(drift.definition.drift_goal)+100;drift._complete_course()
	check("drift_target_completed_actual_receipt",hud.current.outcome=="DRIFT COMPLETE" and hud.current.place==0 and hud.current.settled and deltas_match(before),hud.current)
	check("active_world_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==pointer)
	print("RACE RESULTS HUD: ","PASS" if failures.is_empty() else "FAIL "+str(failures));quit(0 if failures.is_empty() else 1)
