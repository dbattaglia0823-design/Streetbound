extends SceneTree
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String, ok: bool, detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func mouse(at: Vector2,pressed: bool,button: int=MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var event:=InputEventMouseButton.new();event.position=at;event.pressed=pressed;event.button_index=button
	return event
class VisualRoad:
	extends Node2D
	var half_width:=5.0
	func surface_at(px: Vector2) -> Dictionary:
		var p:=px/20.0
		var a:=Geometry2D.get_closest_point_to_segment(p,Vector2.ZERO,Vector2(0,30))
		var b:=Geometry2D.get_closest_point_to_segment(p,Vector2(0,30),Vector2(30,30))
		return {"name":"ASPHALT" if minf(p.distance_to(a),p.distance_to(b))<=half_width else "GRASS"}

func check_visual_guidance() -> void:
	var road:=VisualRoad.new()
	root.add_child(road)
	var nav:=preload("res://scripts/world/race_navigation.gd").new()
	var raw:=PackedVector2Array([Vector2.ZERO,Vector2(0,30),Vector2(30,30)])
	nav.setup(raw)
	var source: PackedVector2Array=nav.points_m.duplicate()
	var display: Dictionary=nav.visual_route(road)
	var points: PackedVector2Array=display.points
	var stations: PackedFloat64Array=display.stations
	var turn_index:=stations.find(30.0)
	check("visual_guidance_dense_smooth_corner",turn_index>=0 and points.size()>source.size() and points[turn_index].distance_to(raw[1])>.5)
	check("visual_guidance_preserves_route_and_endpoints",nav.points_m==source and points[0]==raw[0] and points[-1]==raw[-1] and is_equal_approx(nav.length_m,60.0))
	var largest_turn:=0.0
	for i in range(1,points.size()-1):
		var a:=points[i]-points[i-1]
		var b:=points[i+1]-points[i]
		largest_turn=maxf(largest_turn,absf(a.angle_to(b)))
	check("visual_guidance_turn_has_no_right_angle_kink",largest_turn<PI/4.0,largest_turn)
	road.half_width=.55
	nav.setup(raw)
	display=nav.visual_route(road)
	points=display.points
	var paved:=true
	for i in range(1,points.size()):
		for fraction in [0.0,.25,.5,.75,1.0]:
			if road.surface_at(points[i-1].lerp(points[i],fraction)*20.0).name!="ASPHALT":paved=false
	check("visual_guidance_does_not_cut_narrow_corner",paved)
	nav.setup(raw,true)
	display=nav.visual_route(null)
	points=display.points
	check("visual_guidance_closed_route_seam_is_continuous",points[0].is_equal_approx(points[-1]))
	road.queue_free()

func run() -> void:
	check_visual_guidance()
	var game: Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.vehicle.set_physics_process(false)
	# Drive the real career event and pursuit state machine deterministically.
	# No real police movement, fuel drain, or persistent reward writes in this fixture.
	var police: Node = game.police_pursuit
	police.set_physics_process(false)
	game.vehicle_ownership.persist_enabled = false
	game.vehicle_ownership.balance = 32000
	game.vehicle_ownership.underground_reputation = 0
	game.vehicle_damage_service.persist_enabled = false
	game.vehicle_damage_service.set_physics_process(false)
	game.vehicle_damage_service.repair_full()
	game.vehicle_damage_service.fuel.refill()
	game.vehicle_damage_service._apply_drive_condition()
	var flow: Node=game.ground.get_node("AmbientTraffic")
	flow.set_physics_process(false);flow.clear_traffic()
	for race in get_nodes_in_group("streetbound_race"):race.set_physics_process(false)
	var map: Node=get_first_node_in_group("streetbound_world_map_hud")
	var action:=InputEventAction.new();action.action="map";action.pressed=true
	map._input(action);map._process(.01)
	check("map_action_opens_atlas_above_driving_UI",map.large and map.full.visible and map.layer==19)
	paused=true;map._process(.01)
	check("pause_menus_are_not_hidden_behind_the_atlas",not map.full.visible)
	paused=false;map._input(action);map._process(.01)
	map.mini_view._gui_input(mouse(Vector2(20,20),true));map._process(.01)
	check("clicking_minimap_opens_atlas",map.large and map.full.visible)
	map.large=false
	var authored_count:int=game.ground.data.editor_races.size()
	check("all_authored_races_are_registered",authored_count>=3 and game.extra_races.size()==authored_count and map.races.size()==authored_count)
	game.vehicle_ownership.car_xp[game.vehicle_ownership.active_id]=preload("res://scripts/vehicle/race_progression.gd").car_threshold(50)
	var starts: Array[Vector2]=[]
	for event in game.extra_races:
		check(str(event.race_title)+"_available",event.available and event._prepare_guidance())
		var nav: RefCounted=event.navigation
		check(str(event.race_title)+"_real_route_length",nav.length_m>=100)
		var separate:=true
		for start in starts:separate=separate and Vector2(event.start_m).distance_to(start)>100
		starts.append(event.start_m)
		check(str(event.race_title)+"_distinct_start_circle",separate and event.start_radius_m>0)
		game.vehicle.position=event.start_m*20;game.vehicle.rotation=event.heading.angle()+PI/2
		game.vehicle.linear_velocity=Vector2.ZERO;game.vehicle.reset_physics_interpolation()
		check(str(event.race_title)+"_can_stage_inside_circle",event.can_stage())
		game.vehicle.linear_velocity=event.heading*6.7056
		check(str(event.race_title)+"_rolling_F_interaction_is_available",event.can_stage())
		var start_key:=InputEventKey.new();start_key.keycode=KEY_F;start_key.physical_keycode=KEY_F;start_key.pressed=true
		event._unhandled_input(start_key)
		check(str(event.race_title)+"_F_starts_race",event.state=="countdown" and not event.rivals.is_empty())
		var another: Node=game.extra_races[1] if event==game.extra_races[0] else game.extra_races[0]
		check("another_event_cannot_stage_during_active_race",not another.can_stage())
		check(str(event.race_title)+"_quit_clears_active_state",event.quit_race())
	# Current three races are legal. Keep the career escape-before-reward
	# regression by configuring an independent authored heat event in memory.
	var Authored=preload("res://scripts/world/authored_race.gd")
	var event=Authored.new()
	event.world=game.ground;event.player=game.vehicle;event.economy=game.vehicle_ownership;event.police=police
	event.network=game.extra_races[0].network
	event.definition=game.extra_races[0].definition.duplicate(true)
	event.definition.id="race-escape-fixture";event.definition.name="Escape fixture"
	event.definition.repeatable=true;event.definition.race_heat=1;event.definition.escape_time_limit=90
	event.definition.required_underground_rep=0;event.definition.opponent_pool=[];event.definition.enemy_starts=[]
	game.ground.add_child(event);event.set_physics_process(false)
	game.vehicle.position=event.start_m*20;game.vehicle.rotation=event.heading.angle()+PI/2;game.vehicle.linear_velocity=Vector2.ZERO
	check("synthetic_authored_heat_race_stages",event.available and event.start_race())
	event._physics_process(3.05)
	check("authored_heat_starts_pursuit_after_countdown",event.state=="running" and police.wanted_level>0)
	var before_reward: int=game.vehicle_ownership.balance
	var before_rep: int=game.vehicle_ownership.underground_reputation
	var from: Vector2=game.vehicle.position/20
	var to: Vector2=event.finish_m
	var steps:=ceili(from.distance_to(to)/2)
	for i in range(1,steps+1):
		game.vehicle.position=from.lerp(to,float(i)/steps)*20
		game.vehicle.linear_velocity=event.heading*20
		event._physics_process(.1)
		if event.awaiting_escape or event.state!="running":break
	check("authored_heat_finish_waits_for_escape",event.awaiting_escape and event.state=="running" and police.wanted_level>0)
	check("no_reward_before_escape",game.vehicle_ownership.balance==before_reward and game.vehicle_ownership.underground_reputation==before_rep)
	if police.wanted_level>0:police._escape()
	event._physics_process(.1)
	check("escape_finishes_authored_race_and_awards_cash_rep",event.state=="results" and game.vehicle_ownership.balance>before_reward and game.vehicle_ownership.underground_reputation>before_rep)
	event._physics_process(10.0)
	game.vehicle.position=event.start_m*20;game.vehicle.rotation=event.heading.angle()+PI/2;game.vehicle.linear_velocity=Vector2.ZERO
	check("repeatable_authored_heat_fixture_can_restart",event.start_race())
	event._physics_process(3.05)
	var before_invalid: int=game.vehicle_ownership.balance
	game.vehicle.position=event.finish_m*20;event._physics_process(.1)
	check("teleport_does_not_credit_finish",event.state=="running" and not event.awaiting_escape and event.next_checkpoint==1 and game.vehicle_ownership.balance==before_invalid)
	event.quit_race()
	if police.wanted_level>0:police._escape()
	event.queue_free()
	game.vehicle.position=game.ground.spawn_position();game.vehicle.linear_velocity=Vector2.ZERO
	var gps: Node=map.waypoints
	var target: Vector2=game.extra_races[0].start_m
	check("player_can_set_a_race_waypoint",gps.set_destination(target,"Authored race waypoint") and gps.navigation!=null)
	check("waypoint_has_road_route_and_distance",gps.active and gps.remaining_m>100,[gps.remaining_m,gps.status])
	var waypoint_paved:=true
	if gps.navigation!=null:
		for p in gps.navigation.points_m:
			if str(game.ground.surface_at(p*20).name) not in ["ASPHALT","GRAVEL","DIRT"]:waypoint_paved=false;break
	check("GPS_does_not_draw_cross_country_shortcuts",waypoint_paved)
	var revision:=int(gps.route_revision)
	game.vehicle.position=Vector2(416,403)*20
	gps._clock=0;gps._retry_clock=0;gps._process(.4)
	check("GPS_reroutes_after_leaving_the_route",gps.route_revision>revision and gps.active and gps.navigation!=null)
	if gps.navigation!=null and float(gps.navigation.length_m)>200:
		game.vehicle.position=gps.navigation.point_at(150)*20
		gps._clock=0;gps._retry_clock=5;gps._process(.4)
		revision=int(gps.route_revision)
		game.vehicle.position=gps.navigation.point_at(100)*20
		gps._clock=0;gps._retry_clock=0;gps._process(.4)
		check("GPS_reroutes_after_sustained_backtracking",gps.route_revision>revision)
	game.vehicle.position=target*20;gps._clock=0;gps._process(.4)
	check("arrival_clears_route",not gps.active and gps.navigation==null and gps.status.begins_with("Arrived"))
	map._select_race(game.extra_races[1])
	check("atlas_race_selection_routes_to_actual_start",gps.active and gps.destination_name==game.extra_races[1].race_title and gps.destination_m==game.extra_races[1].start_m)
	check("race_markers_exist_on_atlas_and_minimap",map.full_view.activity_overlay.races.size()==authored_count and map.mini_view.activity_overlay.races.size()==authored_count)
	map._refresh_atlas()
	map.atlas_category.select(1)
	map._filter_atlas()
	check("atlas_race_filter_displays_only_races",not map.full_view.activity_overlay.atlas_entries.is_empty() and map.full_view.activity_overlay.atlas_entries.all(func(row: Dictionary)->bool:return row.category=="Races"))
	map.atlas_search.text="zz-no-matching-destination"
	map._filter_atlas()
	check("atlas_search_filters_pins_and_list",map.full_view.activity_overlay.atlas_entries.is_empty())
	map.atlas_search.text=""
	map.atlas_category.select(0)
	map._filter_atlas()
	var view: Control=map.full_view
	var old_target: Vector2=gps.destination_m
	view._gui_input(mouse(Vector2(400,300),true))
	var move:=InputEventMouseMotion.new();move.position=Vector2(440,300);move.relative=Vector2(40,0)
	view._gui_input(move);view._gui_input(mouse(move.position,false))
	check("panning_atlas_does_not_set_waypoint",gps.destination_m==old_target)
	view._gui_input(mouse(Vector2(400,300),true));view._gui_input(mouse(Vector2(400,300),false))
	check("clicking_atlas_sets_waypoint",gps.active and gps.destination_m!=old_target)
	view._gui_input(mouse(Vector2(400,300),true,MOUSE_BUTTON_RIGHT))
	check("right_click_clears_waypoint",not gps.active and gps.navigation==null)
	check("invalid_destination_preserves_existing_state",not gps.set_destination(Vector2.INF) and not gps.active)
	game.queue_free();await process_frame
	print("RACES AND WAYPOINTS: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
