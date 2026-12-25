extends SceneTree
## Map archive handshake and map-authored friend race rule regression.
const Publication = preload("res://scripts/world/world_publication.gd")
const Race = preload("res://scripts/network/online_friend_race.gd")
const Navigation = preload("res://scripts/world/race_navigation.gd")
const Grid = preload("res://scripts/world/race_start_grid.gd")
const Standings = preload("res://scripts/network/online_race_standings.gd")
const Session = preload("res://scripts/network/online_session.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures.append(label)

func _run() -> void:
	# Published maps require the current wire protocol, not its historical version.
	check("published_map_accepts_current_protocol",
		Session.PROTOCOL_VERSION >= 18 and Session.compatible_protocol(Session.PROTOCOL_VERSION))
	check("published_map_rejects_obsolete_and_future_protocols",
		not Session.compatible_protocol(12) and
		not Session.compatible_protocol(Session.PROTOCOL_VERSION - 1) and
		not Session.compatible_protocol(Session.PROTOCOL_VERSION + 1))
	var local: Dictionary = Publication.network_identity()
	check("default_world_has_real_sha256", local.has("id") and
		str(local.get("sha256","")).length() == 64)
	check("same_world_content_is_admitted", Publication.same_network_identity(local,local))
	var modified: Dictionary = local.duplicate(true)
	modified["sha256"] = "0".repeat(64)
	check("same_name_different_compiled_map_rejected",
		not Publication.same_network_identity(local, modified))
	modified = local.duplicate(true)
	modified["id"] = "different-map.world.json"
	check("different_published_map_id_rejected",
		not Publication.same_network_identity(local, modified))
	check("incomplete_world_identity_denied",
		not Publication.same_network_identity(local, {}) and
		not Publication.same_network_identity({}, {}))
	var nav := Navigation.new()
	nav.setup(PackedVector2Array([Vector2(100,500),Vector2(600,500)]),false)
	var sprint: Dictionary = {"id":"race-main-street","name":"Downtown Sprint",
		"mode":"sprint","points":[{"x":100.0,"y":500.0},{"x":600.0,"y":500.0}],
		"formation":"single_file","enemy_starts":[],"laps":1,"checkpoint_radius":12}
	sprint["multiplayer_reward_custom"]=true
	sprint["multiplayer_reward_cash"]=8600
	sprint["multiplayer_reward_player_xp"]=2600
	sprint["multiplayer_reward_car_xp"]=1300
	sprint["multiplayer_reward_part_chance"]=45
	var record: Dictionary = Race.authored_event_spec(sprint,nav)
	check("custom_sprint_has_world_route_and_gate_sequence",record.get("kind","")=="street" and
		record.get("length",0.0) >= 500.0 and record.get("gates",[]).size() >= 8)
	check("custom_sprint_uses_map_builder_title_and_radius",
		record.get("title","") == "Downtown Sprint" and
		float(record.get("gate_radius",0)) == 12.0)
	var shaped:Dictionary=sprint.duplicate(true)
	shaped.points.insert(1,{"x":350.0,"y":500.0,"shape":[[-2,-2],[2,-2],[2,12],[-2,12]]})
	shaped.points[0].shape=[[-40,-5],[15,-5],[15,5],[-40,5]]
	shaped.points[-1].shape=[[-2,-8],[2,-8],[2,8],[-2,8]]
	var shape_record:Dictionary=Race.authored_event_spec(shaped,nav)
	var shaped_gates:Array=shape_record.get("gates",[]).filter(func(g:Dictionary):return g.has("shape"))
	check("polygon_sprint_retains_route_security_and_custom_finish",shape_record.get("custom_gates",false) and shape_record.gates.size()>=record.gates.size() and shaped_gates.size()==2 and shape_record.gates[-1].has("shape"))
	if shaped_gates.size()==2:
		var gate:Dictionary=shaped_gates[0]
		check("asymmetric_polygon_swept_positive_and_negative_side",Race.passed_directional_gate(Vector2(340,510),Vector2(360,510),gate) and not Race.passed_directional_gate(Vector2(340,496),Vector2(360,496),gate))
		check("polygon_direction_not_reversible",not Race.passed_directional_gate(Vector2(360,510),Vector2(340,510),gate))
		check("polygon_does_not_skip_prior_required_gate",Race.next_circuit_gate_index(0,Vector2(340,510),Vector2(360,510),shape_record.gates)==0)
	var start_only:Dictionary=sprint.duplicate(true);start_only.points[0].shape=shaped.points[0].shape
	var start_spec:Dictionary=Race.authored_event_spec(start_only,nav)
	check("start_only_polygon_leaves_every_generated_gate_unchanged",not start_spec.is_empty() and start_spec.gates==record.gates and not start_spec.start_shape.is_empty())

	check("authored_route_carries_same_local_prize_configuration_on_host_and_guest",
		record.get("reward_settings",{}).get("multiplayer_reward_cash",0)==8600 and
		record.get("reward_settings",{}).get("multiplayer_reward_part_chance",0)==45)
	check("legal_authored_street_race_has_no_heat", int(record.get("race_heat",-1)) == 0)
	var illegal: Dictionary = sprint.duplicate(true)
	illegal["race_heat"] = 3
	check("underground_race_preserves_host_authored_heat", int(Race.authored_event_spec(illegal,nav).get("race_heat",0)) == 3)
	check("invalid_heat_does_not_start_pursuit", Race.authored_race_heat({"race_heat":99}) == 0 and Race.authored_race_heat({"race_heat":"5"}) == 0 and Race.authored_race_heat({"race_heat":2.5}) == 0)
	var invalid_rewards: Dictionary=sprint.duplicate(true)
	invalid_rewards["multiplayer_reward_cash"]=9007199254740992
	check("online_controller_rejects_unrepresentable_published_reward_profiles",
		Race.authored_event_spec(invalid_rewards,nav).is_empty())
	var player: Dictionary = Race.authored_grid_pose(sprint,0)
	var second: Dictionary = Race.authored_grid_pose(sprint,1)
	var fourth: Dictionary = Race.authored_grid_pose(sprint,3)
	check("single_file_grid_extends_without_authored_AI_slots",
		Grid.separated(player,second) and Grid.separated(second,fourth))
	var closed := Navigation.new()
	closed.setup(PackedVector2Array([Vector2(250,250),Vector2(475,250),
		Vector2(475,475),Vector2(250,475)]),true)
	var circuit: Dictionary = {"id":"race-main-circuit","name":"Uptown Ring",
		"mode":"circuit","points":[{"x":250.0,"y":250.0},{"x":475.0,"y":250.0},
			{"x":475.0,"y":475.0},{"x":250.0,"y":475.0}],
		"laps":3,"enemy_starts":[]}
	var lap: Dictionary = Race.authored_event_spec(circuit,closed)
	check("map_builder_circuit_supports_three_validated_laps",
		lap.get("kind","")=="circuit" and lap.get("laps",0)==3 and
		lap.get("gates",[]).size()>=8)
	var custom_circuit:Dictionary=circuit.duplicate(true)
	custom_circuit.points[0].shape=[[-8,-8],[8,-8],[8,8],[-8,8]]
	custom_circuit.points[2].shape=[[-7,-7],[7,-7],[7,7],[-7,7]]
	var custom_lap:=Race.authored_event_spec(custom_circuit,closed)
	check("custom_circuit_has_ordered_interior_and_lap_finish_shapes",not custom_lap.is_empty() and custom_lap.laps==3 and custom_lap.gates[-1].has("shape") and custom_lap.gates.filter(func(g:Dictionary):return g.has("shape")).size()==2)

	check("author_does_not_register_open_track_as_circuit",
		Race.authored_event_spec(circuit,nav).is_empty())
	check("author_does_not_register_tiny_route",
		Race.authored_event_spec(sprint, Navigation.new()).is_empty())
	var entries: Dictionary = {1:{"name":"Host","status":"finished","ms":25000},
		2:{"name":"Friend","status":"dnf"}}
	var finishes: Array = [{"id":1,"name":"Host","ms":25000}]
	var key := "published-ci.world.json/abcdef123456/race-main-street"
	var settled: Dictionary = Standings.settle({},entries,finishes,"street",1,key)
	check("personal_best_is_stored_under_published_event_identity",
		settled.has(1) and settled[1].get("best_ms",{}).get(key,0)==25000)
	check("same_race_cannot_double_award_custom_points",
		Standings.settle(settled,entries,finishes,"street",1,key)==settled)
	print("MAP-INDEPENDENT FRIEND RACING: %s" %
		("PASS" if failures.is_empty() else "FAIL " + str(failures)))
	quit(0 if failures.is_empty() else 1)
