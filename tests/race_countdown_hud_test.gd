extends SceneTree
## Actual authored race start and real director transitions. No movement or
## reward behavior is simulated by the HUD, and no user's profile is used.
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func centered(hud:Node)->bool:
	var rect:Rect2=hud.panel.get_global_rect();var view:=root.get_visible_rect().size
	var label:Rect2=hud.number.get_global_rect()
	return absf(rect.get_center().x-view.x*.5)<1 and rect.position.y>=36 and rect.end.y<view.y*.35 and rect.position.x>=0 and rect.end.x<=view.x and rect.encloses(label)
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	root.size=Vector2i(1440,900)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game);await frames(12)
	var hud:Node=game.race_countdown_hud
	check("one_scene_local_countdown_no_idle_overlay",is_instance_valid(hud) and get_nodes_in_group("streetbound_race_countdown").size()==1 and not hud.panel.visible)
	game.vehicle_ownership.persist_enabled=false
	game.vehicle.set_physics_process(false)
	game.ground.get_node("AmbientTraffic").enabled=false
	game.ground.get_node("AmbientTraffic").clear_traffic()
	game.police_pursuit.set_physics_process(false)
	var race:Node=game.extra_races[0]
	race.set_physics_process(false)
	Grid.teleport(game.vehicle,Grid.pose(race.start_m,race.heading));game.ground.stream_at(game.vehicle.global_position);await frames(5)
	# A real prior outcome must remain intact but yield screen space.
	var results:Node=game.race_results_hud
	results.present("qa-prior","final",race.race_title,"VICTORY",1,{"result":"completed","cash":5})
	var prior:Dictionary=results.current.duplicate(true);var deadline:int=results._deadline
	if not check("real_authored_start",race.start_race()):quit(1);return
	hud._process(.06)
	check("real_staged_three_top_center",race.state=="countdown" and hud.card_visible() and hud.number.text=="3" and centered(hud),hud.panel.get_global_rect())
	results._update_visibility(Time.get_ticks_msec())
	check("countdown_prioritizes_without_erasing_prior_receipt",not results.panel.visible and results.current==prior and results._deadline==deadline)
	game._career_notice("SEPARATE QA ACTIVITY");await frames(3)
	var notice:Label=game._notice_layer.get_child(0)
	check("separate_notice_below_countdown",notice.get_global_rect().position.y>=hud.panel.get_global_rect().end.y,[notice.get_global_rect(),hud.panel.get_global_rect()])
	if DisplayServer.get_name()!="headless":
		root.size=Vector2i(960,600);await frames(4)
		check("real_compact_view_centered",centered(hud),hud.panel.get_global_rect())
	race._physics_process(1.02);hud._process(.06)
	check("real_director_two",race.state=="countdown" and hud.number.text=="2",race.countdown)
	paused=true;hud._process(.06)
	check("paused_game_does_not_show_countdown",not hud.panel.visible and hud.number.text=="2")
	paused=false;hud._process(.06)
	check("same_two_resumes_without_restarting",hud.card_visible() and hud.number.text=="2")
	race._physics_process(1.01);hud._process(.06)
	check("real_director_one",race.state=="countdown" and hud.number.text=="1",race.countdown)
	race._physics_process(1.01);hud._process(.06)
	var go_deadline:int=hud._go_until
	check("GO_only_actual_running_state",race.state=="running" and hud.number.text=="GO" and hud.card_visible() and go_deadline>Time.get_ticks_msec())
	hud._process(.06)
	check("repeated_running_does_not_restart_GO",hud._go_until==go_deadline)
	# GO expiry uses the monotonic render clock, not a simulated new race.
	hud._go_until=Time.get_ticks_msec()-1;hud._process(.06)
	check("expired_GO_is_hidden_and_does_not_reappear",not hud.card_visible() and hud.number.text.is_empty())
	hud._process(.06)
	check("late_running_state_does_not_fabricate_GO",not hud.card_visible())
	race.quit_race();await frames(3)
	Grid.teleport(game.vehicle,Grid.pose(race.start_m,race.heading))
	if check("real_restart",race.start_race()):
		hud._process(.06)
		check("new_run_restarts_countdown_at_three",hud.number.text=="3")
		race.quit_race();hud._process(.06)
		check("actual_cancel_clears_without_GO",not hud.card_visible() and hud.number.text.is_empty())
	check("current_local_split_disables_race_overlay",game.local_split_screen.start_split([42]) and not hud.visible and not hud.card_visible())
	game.local_split_screen.stop_split();await frames(3)
	check("return_from_split_keeps_idle_countdown_hidden",not hud.card_visible())
	print("RACE COUNTDOWN HUD: PASS" if failures==0 else "RACE COUNTDOWN HUD: FAIL "+str(failures))
	quit(0 if failures==0 else 1)
