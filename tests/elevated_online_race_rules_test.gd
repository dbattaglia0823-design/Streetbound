extends SceneTree
## Rule regression using the real baked world, layer contacts and host
## progress methods. No network packet can supply grade or gate progress.
const Race = preload("res://scripts/network/online_friend_race.gd")
const Nav = preload("res://scripts/world/race_navigation.gd")
const Authored = preload("res://scripts/world/authored_race.gd")
const Network = preload("res://scripts/world/traffic_network.gd")
const Grid = preload("res://scripts/world/race_start_grid.gd")
const Objectives = preload("res://scripts/world/objective_road_layer.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const Vehicle = preload("res://scenes/vehicle.tscn")
const Session = preload("res://scripts/network/online_session.gd")

class FixtureWorld extends MorrowCoast:
	var fixture: Dictionary
	func _ready() -> void:
		_initialize_archive(fixture,true,false)

class HostWorld extends Node2D:
	var world: Node2D
	var local_vehicle: VehicleController2D
	var peer_cars: Dictionary = {}
	var friend_robbery: Node2D

class HostSession extends Node:
	var hosting := true
	var active := false

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL",label])
	if not condition:
		failures.append(label)

func _at(car: VehicleController2D, p: Vector2, layer: int) -> bool:
	car.global_position = p * 20.0
	if layer == 0:
		return car.reconcile_road_contact(-1, 0.0)
	var grade: Dictionary = Objectives.contact(car.surface_provider,p,layer)
	return not grade.is_empty() and car.reconcile_road_contact(int(grade.road), float(grade.height_m))

func _record(car: VehicleController2D, at: Vector2, layer: int, gate: int = 0) -> Dictionary:
	var supported := _at(car,at,layer)
	return {"status":"racing","prev_position":car.global_position,"prev_level_ok":supported and layer==-1,"next_gate":gate,"lap":1,"off_route_seconds":0.0,"prev_progress":0.0}

func _exercise_gates(controller: Node2D, car: VehicleController2D, key: String, kind: String) -> void:
	if not controller._configure_event(key):
		check(kind + "_event_configured", false)
		return
	controller.state = "running"
	var event: Dictionary = controller.race_events[key]
	var first: Dictionary = event.gates[0]
	var at: Vector2 = first.position
	var forward: Vector2 = first.forward
	var before := at - forward * 2.0
	var after := at + forward * 2.0
	var step: Callable = controller._host_evaluate_circuit if kind=="circuit" else controller._host_evaluate_street
	# Every assertion invokes the same host gate evaluator as a live race.
	controller.entries = {1:_record(car,before,-1)}
	check(kind + "_wrong_layer_contact", _at(car,after,0))
	step.call(0.1)
	check(kind + "_surface_crossing_cannot_advance",controller.entries[1].next_gate==0)
	controller.entries = {1:_record(car,before,0)}
	check(kind + "_actual_tunnel_contact",_at(car,after,-1))
	step.call(0.1)
	check(kind + "_prior_wrong_layer_cannot_advance",controller.entries[1].next_gate==0)
	controller.entries = {1:_record(car,before,-1)}
	check(kind + "_valid_current_tunnel_contact",_at(car,after,-1))
	step.call(0.1)
	check(kind + "_same_layer_forward_crossing_advances_one",controller.entries[1].next_gate==1)
	controller.entries = {1:_record(car,after,-1)}
	check(kind + "_reverse_setup",_at(car,before,-1))
	step.call(0.1)
	check(kind + "_reverse_crossing_does_not_advance",controller.entries[1].next_gate==0)
	var later: Dictionary = event.gates[2]
	var later_p: Vector2 = later.position
	var later_dir: Vector2 = later.forward
	controller.entries = {1:_record(car,later_p-later_dir*2.0,-1)}
	check(kind + "_later_gate_setup",_at(car,later_p+later_dir*2.0,-1))
	step.call(0.1)
	check(kind + "_cannot_skip_prior_gates",controller.entries[1].next_gate==0)
	controller.entries = {1:_record(car,before,-1)}
	check(kind + "_airborne_setup",_at(car,after,-1))
	car._jump={"test":true}
	step.call(0.1)
	check(kind + "_airborne_crossing_rejected",controller.entries[1].next_gate==0)
	car._clear_jump()
func _exercise_custom(controller:Node2D,car:VehicleController2D)->void:
	var key:="race-grade-sprint"
	if not controller.race_events.has(key):return
	var event:Dictionary=controller.race_events[key]
	if not event.grid.points[0].has("shape"):return
	check("local_canonical_start_shape_registered",not event.start_shape.is_empty())
	check("generated_anti_shortcut_gates_and_custom_finish_retained",event.gates.size()>=8 and event.gates[-1].has("shape") and event.gates.filter(func(g:Dictionary):return g.has("shape")).size()==2)
	var ordered:=true
	for i in range(1,event.gates.size()):ordered=ordered and float(event.gates[i].station)>float(event.gates[i-1].station)
	check("all_required_gate_stations_are_ordered",ordered)
	controller._configure_event(key)
	var anchor:=Vector2(event.start_shape.x,event.start_shape.y)
	check("custom_start_extends_beyond_legacy_circle_on_real_layer",_at(car,anchor+Vector2(-40,0),-1) and controller._near_start(car) and controller._nearest_available_event(car)==key)
	check("custom_start_excludes_corner_inside_legacy_circle",_at(car,anchor+Vector2(0,12),-1) and not controller._near_start(car) and controller._nearest_available_event(car).is_empty())
	check("custom_start_wrong_grade_rejected",_at(car,anchor,0) and not controller._near_start(car))
	var invalid:Dictionary=event.grid.duplicate(true)
	invalid.points[1].shape=[[-3,-3],[3,3],[-3,3],[3,-3]]
	check("malformed_local_shape_cannot_register",Race.authored_event_spec(invalid,event.navigation,controller.online_world.world).is_empty())
	var index:int=-1
	for i in event.gates.size()-1:
		if event.gates[i].has("shape"):index=i;break
	check("custom_interior_required",index>=0)
	if index<0:return
	controller._configure_event(key)
	controller.state="running"
	var gate:Dictionary=event.gates[index]
	var at:Vector2=gate.position;var forward:Vector2=gate.forward
	var before:=at-forward*2.1
	var after:=at+forward*2.1
	# Both sampled centers lie beyond the thin shape: the swept intersection
	# must still advance once, only with the host's actual level and direction.
	controller.entries={1:_record(car,before,-1,index)}
	check("custom_actual_tunnel_contact",_at(car,after,-1))
	controller._host_evaluate_street(.1)
	check("custom_swept_thin_polygon_advances",controller.entries[1].next_gate==index+1)
	controller.entries={1:_record(car,after,-1,index)}
	_at(car,before,-1);controller._host_evaluate_street(.1)
	check("custom_wrong_direction_rejected",controller.entries[1].next_gate==index)
	controller.entries={1:_record(car,before,0,index)}
	_at(car,after,-1);controller._host_evaluate_street(.1)
	check("custom_previous_wrong_grade_rejected",controller.entries[1].next_gate==index)
	var side:=forward.orthogonal()*10.0
	controller.entries={1:_record(car,before+side,-1,index)}
	check("custom_miss_still_on_tunnel",_at(car,after+side,-1))
	controller._host_evaluate_street(.1)
	check("custom_polygon_miss_rejected",controller.entries[1].next_gate==index)
	controller.entries={1:_record(car,before,-1,index)}
	_at(car,after,0);controller._host_evaluate_street(.1)
	check("custom_current_wrong_grade_rejected",controller.entries[1].next_gate==index)
	controller.entries={1:_record(car,before,-1,index)}
	_at(car,after,-1);car._jump={"test":true};controller._host_evaluate_street(.1);car._clear_jump()
	check("custom_airborne_rejected",controller.entries[1].next_gate==index)
	controller.entries={1:_record(car,before,-1,index)}
	_at(car,after,-1);controller._host_evaluate_street(.1)
	# Crossing the previous polygon again cannot advance the next gate.
	controller.entries[1].prev_position=before*20.0
	controller.entries[1].prev_level_ok=true
	_at(car,after,-1);controller._host_evaluate_street(.1)
	check("custom_replay_cannot_advance_next_gate",controller.entries[1].next_gate==index+1)


func _run() -> void:
	check("matching_protocol_only",Session.PROTOCOL_VERSION==32 and Session.compatible_protocol(32) and not Session.compatible_protocol(31) and not Session.compatible_protocol(30) and not Session.compatible_protocol(29) and not Session.compatible_protocol(28) and not Session.compatible_protocol(27))
	var args := OS.get_cmdline_user_args()
	if args.size()!=1:
		quit(1)
		return
	var data: Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not data is Dictionary:
		quit(1)
		return
	var world := FixtureWorld.new()
	world.fixture=data
	world.editor_render_only=true
	root.add_child(world)
	check("actual_baked_world_and_elevation_loaded",world.initialization_complete and world.has_road_elevation)
	if not world.initialization_complete:
		quit(1)
		return
	var car: VehicleController2D=Vehicle.instantiate()
	car.surface_provider=world
	car.external_input=true
	root.add_child(car)
	car.set_physics_process(false)
	var graph:=Network.new()
	graph.build(world.data,true,false,true)
	var host:=HostWorld.new()
	host.world=world
	host.local_vehicle=car
	var session:=HostSession.new()
	var controller:=Race.new()
	controller.online_world=host
	controller.session=session
	# Let the actual authored race build its directed race route before
	# validating the network catalog; do not substitute straight XY lines.
	for def in world.data.editor_races:
		var authored:=Authored.new()
		authored.definition=def
		authored.world=world
		authored.player=car
		authored.network=graph
		root.add_child(authored)
		authored.set_physics_process(false)
		check("elevated_course_never_samples_unrelated_xy_ground_"+str(def.mode),
			authored._prepare_guidance() and authored.navigation._ground_provider==null)
		var nav:=Nav.new()
		nav.setup(authored.preview_course(),def.mode=="circuit")
		var event:=Race.authored_event_spec(def,nav,world)
		check("directed_same_layer_route_%s" % def.mode,authored.available and not event.is_empty() and event.get("road_layer",0)==-1 and event.gates.size()>=8)
		if event.is_empty():
			print("UNSUPPORTED ",def.id," path samples=",nav.points_m.size()," length=",nav.length_m)
			for at in nav.points_m:
				if Race.flat_contact(world,at,-1).is_empty():
					print("first unsupported route sample ",at)
					break
			authored.queue_free()
			continue
		controller.race_events[def.id]=event
		var invalid: Dictionary=def.duplicate(true)
		invalid.points[-1].road_layer=0
		check("mixed_levels_rejected_"+str(def.mode),Race.authored_event_spec(invalid,nav,world).is_empty())
		invalid=def.duplicate(true);invalid.race_heat=2
		check("hot_elevated_pursuit_not_advertised_"+str(def.mode),Race.authored_event_spec(invalid,nav,world).is_empty())
		invalid=def.duplicate(true);invalid.competition="drift"
		check("unsupported_special_scoring_rejected_"+str(def.mode),Race.authored_event_spec(invalid,nav,world).is_empty())
		invalid=def.duplicate(true);invalid.enemy_starts[0]={"x":100,"y":100,"rotation":90}
		check("unsupported_grid_rejected_"+str(def.mode),Race.authored_event_spec(invalid,nav,world).is_empty())
		check("no_trusted_world_rejected_"+str(def.mode),Race.authored_event_spec(def,nav).is_empty())
		invalid=def.duplicate(true);invalid.enemy_starts=[]
		check("all_generated_fallback_slots_supported_"+str(def.mode),not Race.authored_event_spec(invalid,nav,world).is_empty())
		if def.mode=="circuit":
			invalid.player_start={"x":255,"y":380,"rotation":90}
			check("fallback_slot_on_ramp_rejected",Race.authored_event_spec(invalid,nav,world).is_empty())
		var bad_nav:=Nav.new()
		bad_nav.setup(PackedVector2Array([event.start,Vector2(500,510),Vector2(500,600)]),def.mode=="circuit")
		check("unsupported_route_samples_rejected_"+str(def.mode),Race.authored_event_spec(def,bad_nav,world).is_empty())
		authored.queue_free()

	if controller.race_events.has("race-grade-circuit"):
		var record: Dictionary=controller.race_events["race-grade-circuit"]
		controller._configure_event("race-grade-circuit")
		var start: Vector2=record.start
		check("surface_and_tunnel_overlap",str(world.surface_at(start*20.0).name)=="ASPHALT" and not Race.flat_contact(world,start,-1).is_empty())
		check("ground_stage_fixture",_at(car,start,0))
		check("ground_cannot_offer_or_stage_tunnel",controller._nearest_available_event(car).is_empty() and not controller._near_start(car))
		check("actual_tunnel_stage_contact",_at(car,start,-1))
		check("tunnel_event_near_start",controller._nearest_available_event(car)=="race-grade-circuit" and controller._near_start(car))
		var ground_record: Dictionary=record.duplicate(true)
		ground_record.road_layer=0
		controller.race_events["race-ground-overlap"]=ground_record
		check("overlap_selects_only_actual_level_tunnel",controller._nearest_available_event(car)=="race-grade-circuit")
		_at(car,start,0)
		check("overlap_selects_only_actual_level_surface",controller._nearest_available_event(car)=="race-ground-overlap")
		_at(car,start,-1)
		var pose:=Race.authored_grid_pose(record.grid,3)
		check("host_staging_restores_actual_tunnel_contact_and_collision",controller._stage_pose(car,pose) and car.road_layer==-1 and car.road_contact_id()>=0 and car.collision_mask==Elevation.collision_bits(1,-6.0))
		# Layer number alone is insufficient: the host requires the indexed
		# road actually touching the car and no airborne state.
		car.reconcile_road_contact(-1,0.0)
		car.elevation_m=-6.0
		car.road_layer=-1
		check("fabricated_level_without_road_contact_rejected",not controller._layer_eligible(car,-1))
		_at(car,start,-1)
		car.global_position=Vector2(500,500)*20.0
		check("off_pavement_stale_contact_rejected",not controller._layer_eligible(car,-1))
		controller.race_events.erase("race-ground-overlap")
		_at(car,start,0)
		_exercise_gates(controller,car,"race-grade-circuit","circuit")
	if controller.race_events.has("race-grade-sprint"):
		_exercise_gates(controller,car,"race-grade-sprint","street")
		_exercise_custom(controller,car)
	controller.free()
	host.free()
	session.free()
	car.queue_free()
	world.queue_free()
	await process_frame
	print("ELEVATED FRIEND RACE RULES: %s" % ("PASS" if failures.is_empty() else "FAIL "+str(failures)))
	quit(0 if failures.is_empty() else 1)
