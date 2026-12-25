extends SceneTree
## Two real ENet processes on the same explicitly loaded synthetic fixture.
## The real active-world pointer and admitted archive identity stay unchanged.
## No fixture publication is activated. Host-owned actual
## cars and client prediction are used. Only pre-race setup is repositioned;
## the sprint is completed using real driving controls, not gate teleports.
const Publication=preload("res://scripts/world/world_publication.gd")
const Race=preload("res://scripts/network/online_friend_race.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Authored=preload("res://scripts/world/authored_race.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const Online=preload("res://scripts/network/online_world.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)
class ProbeGame extends Node2D:
	var extra_races:Array=[]
	var vehicle_ownership:Node
	var authored_map_markers:Node
	var pause_menu:Node
	var player_garage:Node

const CIRCUIT="race-grade-circuit"
const SPRINT="race-grade-sprint"
var failures: Array[String]=[]

func _initialize()->void:call_deferred("_run")

func check(label:String,valid:bool)->bool:
	print("%s %s" % ["PASS" if valid else "FAIL",label])
	if not valid:failures.append(label)
	return valid

func _poll(predicate:Callable, seconds:float=40.0)->bool:
	var end:=Time.get_ticks_msec()+roundi(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()

func _mark(path:String)->void:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if f!=null:f.store_string("ready")

func _place(car:VehicleController2D,record:Dictionary,index:int,layer:int)->bool:
	var slot:=Race.authored_grid_pose(record.grid,index)
	Grid.teleport(car,slot)
	if layer==0:return car.reconcile_road_contact(-1,0.0)
	var grade:=Objective.contact(car.surface_provider,Grid.point(slot),layer)
	return not grade.is_empty() and car.reconcile_road_contact(int(grade.road),float(grade.height_m))

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=4 or args[0] not in ["host","guest"] or not OS.get_user_data_dir().contains("Streetbound_Elevated"):
		push_error("Use an isolated Streetbound_Elevated QA profile, role, port, local invite file and baked fixture path.")
		quit(1);return
	var role:=str(args[0])
	var port:=int(args[1])
	var invite:=str(args[2])
	var session:Node=root.get_node_or_null("OnlineSession")
	var pointer_sha:=FileAccess.get_sha256(Publication.MANIFEST)
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[3]))
	if not check("identical_local_test_fixture_identity",data is Dictionary and data.name=="Elevated Friend Race QA Fixture" and not pointer_sha.is_empty()):
		quit(1);return
	print("Local explicit fixture SHA: ", FileAccess.get_sha256(args[3])," active pointer SHA: ",pointer_sha)
	if role=="host":
		if not check("private_loopback_host",session.host_session("Elevated Host",port,"127.0.0.1")):
			quit(1);return
		var f:=FileAccess.open(invite,FileAccess.WRITE)
		if not check("local_invite_created",f!=null):quit(1);return
		f.store_string(session.get_invite_code());f.close()
	else:
		if not check("found_local_invite",await _poll(func()->bool:return FileAccess.file_exists(invite))):
			quit(1);return
		if not check("guest_joins_same_archive",session.join_invite(FileAccess.get_file_as_string(invite),"Elevated Guest")):
			quit(1);return
		if not check("guest_admitted",await _poll(func()->bool:return session.active and session.players.size()==2)):
			quit(1);return
	# Instantiate production World, Vehicle, AuthoredRace and OnlineWorld
	# directly into a test-only scene. This does not edit/activate a manifest.
	var game:=ProbeGame.new()
	root.add_child(game)
	var world:=FixtureWorld.new()
	world.fixture=data
	game.add_child(world)
	if not check("real_compiled_fixture_loaded",world.initialization_complete and world.has_road_elevation):
		session.leave_session();quit(1);return
	var local:VehicleController2D=Vehicle.instantiate()
	local.surface_provider=world
	local.position=Vector2(data.spawn.position[0],data.spawn.position[1])*20.0
	local.rotation=float(data.spawn.rotation)
	local.external_input=true
	game.add_child(local)
	world.vehicle=local
	var model:=Catalog.find_by_id("mazda-rx-8")
	if not model.is_empty():
		Catalog.select(local,model)
		session.set_local_car(str(model.id))
	var graph:=Network.new()
	graph.build(world.data,true,false,true)
	for def in world.data.editor_races:
		var authored:=Authored.new()
		authored.definition=def
		authored.world=world
		authored.player=local
		authored.network=graph
		game.add_child(authored)
		authored.set_physics_process(false)
		authored.set_process_unhandled_input(false)
		game.extra_races.append(authored)
	var net:=Online.new()
	net.local_vehicle=local
	net.world=world
	game.add_child(net)
	var race:Node=net.friend_race
	check("both_events_discovered_from_real_directed_route",is_instance_valid(race) and race.race_events.has(CIRCUIT) and race.race_events.has(SPRINT) and race.race_events[CIRCUIT].road_layer==-1 and race.race_events[SPRINT].road_layer==-1)
	if failures.size()>0:session.leave_session();quit(1);return
	var circuit:Dictionary=race.race_events[CIRCUIT]
	var sprint:Dictionary=race.race_events[SPRINT]
	if sprint.grid.points[0].has("shape"):
		check("host_and_guest_load_exact_custom_area_and_two_polygon_gates",not sprint.start_shape.is_empty() and sprint.gates.filter(func(g:Dictionary):return g.has("shape")).size()==2)
	if role=="host":
		if not check("host_owns_real_guest_physics_car",await _poll(func()->bool:return session.world_ready_peers.size()==1 and net.peer_cars.size()==1)):
			session.leave_session();quit(1);return
		var id:=int(net.peer_cars.keys()[0])
		var remote:VehicleController2D=net.peer_cars[id]
		check("host_and_guest_overlap_surface_start",_place(local,circuit,0,0) and _place(remote,circuit,1,0))
		race._host_offer()
		check("ground_host_cannot_offer_tunnel_event",race.state=="idle")
		check("host_real_underground_contact",_place(local,circuit,0,-1))
		local.global_rotation=wrapf(local.global_rotation+PI,-PI,PI)
		race._host_offer()
		check("host_offers_underground_circuit",race.state=="lobby" and race.event_id==CIRCUIT)
		check("guest_attempted_wrong_level_ready",await _poll(func()->bool:return FileAccess.file_exists(invite+".wrong-ready")))
		await create_timer(.4).timeout
		check("host_rejects_wrong_level_ready_rpc",not race.entries.has(id))
		check("guest_authoritative_contact_relocated_to_underground_test_grid",_place(remote,circuit,1,-1))
		if check("same_level_guest_ready",await _poll(func()->bool:return race.entries.has(id) and bool(race.entries[id].get("ready",false)))):
			race._host_start()
			check("circuit_countdown_reconciles_both_host_simulated_cars",race.state=="countdown" and local.road_layer==-1 and remote.road_layer==-1 and local.road_contact_id()>=0 and remote.road_contact_id()>=0)
			check("circuit_authoritative_green",await _poll(func()->bool:return race.state=="running"))
			await create_timer(.5).timeout
			check("no_phantom_circuit_gate",race.entries[id].get("next_gate",-1)==0 and race.entries[1].get("next_gate",-1)==0)
			race.started_ms=Time.get_ticks_msec()-race.active_time_limit_ms-1
			check("undriven_circuit_times_out_without_finish",await _poll(func()->bool:return race.state=="results") and race.results.is_empty())
		check("guest_received_circuit_result",await _poll(func()->bool:return FileAccess.file_exists(invite+".circuit-done")))
		race.results_until_ms=Time.get_ticks_msec()-1
		check("race_director_returns_idle",await _poll(func()->bool:return race.state=="idle"))
		check("real_sprint_start_contacts",_place(local,sprint,0,-1) and _place(remote,sprint,1,-1))
		if not sprint.start_shape.is_empty():
			# Actual same-grade but polygon-excluded guest staging, inside
			# old circle. The host may offer from outside that old circle.
			var anchor:=Vector2(sprint.start_shape.x,sprint.start_shape.y)
			Grid.teleport(local,Grid.pose(anchor+Vector2(-40,0),Vector2.LEFT))
			Grid.teleport(remote,Grid.pose(anchor+Vector2(0,12),Vector2.LEFT))
			check("custom_host_and_guest_real_tunnel_grade",local.reconcile_road_contact(int(Objective.contact(local.surface_provider,anchor+Vector2(-40,0),-1).road),-6.0) and remote.reconcile_road_contact(int(Objective.contact(remote.surface_provider,anchor+Vector2(0,12),-1).road),-6.0))
		race._host_offer()
		check("host_offers_same_layer_sprint",race.state=="lobby" and race.event_id==SPRINT)
		if not sprint.start_shape.is_empty():
			check("host_offers_from_custom_area_outside_legacy_radius",local.global_position.distance_to(sprint.start*20)>35*20 and race._near_start(local))
			check("guest_attempted_polygon_excluded_ready",await _poll(func()->bool:return FileAccess.file_exists(invite+".shape-wrong-ready")))
			await create_timer(.3).timeout
			check("host_rejects_real_same_layer_outside_polygon_and_stale_ready",not race.entries.has(id))
			check("relocate_guest_to_actual_custom_area",_place(remote,sprint,1,-1))
		if check("sprint_guest_ready",await _poll(func()->bool:return race.entries.has(id) and bool(race.entries[id].get("ready",false)))):
			race._host_start()
			check("sprint_staged_same_level",race.state=="countdown" and remote.road_layer==-1 and local.road_layer==-1)
			var host_pose:Transform2D=local.global_transform
			var remote_pose:Transform2D=remote.global_transform
			var host_fuel:=local.nitrous_fuel_seconds
			var remote_fuel:=remote.nitrous_fuel_seconds
			var locked_witness:Dictionary={"ticks":0,"exact":true}
			var green:bool=await _poll(func()->bool:
				if race.state=="countdown":
					locked_witness.ticks+=1
					locked_witness.exact=locked_witness.exact and local.race_grid_owned_by(race) and remote.race_grid_owned_by(race) and local.global_transform==host_pose and remote.global_transform==remote_pose and local.linear_velocity.is_zero_approx() and remote.linear_velocity.is_zero_approx() and local.steering==0.0 and remote.steering==0.0 and not local.nitrous_active and not remote.nitrous_active
					# Exercise direct command writes as well as real guest RPCs.
					local.command=Vector4(1,1,1,1);local.nitrous_requested=true
					remote.command=Vector4(1,1,-1,1);remote.nitrous_requested=true
				return race.state=="running"
			)
			check("host_and_authoritative_guest_pose_frozen_until_green",locked_witness.ticks>=15 and locked_witness.exact and local.nitrous_fuel_seconds==host_fuel and remote.nitrous_fuel_seconds==remote_fuel)
			if check("sprint_green",green and not local.race_grid_locked() and not remote.race_grid_locked()):
				# Actual physics, not artificial checkpoint advancement.
				local.command=Vector4(1,0,0,0)
				check("physical_host_and_remote_car_cross_first_gate",await _poll(func()->bool:return int(race.entries[1].get("next_gate",0))>=1 and int(race.entries[id].get("next_gate",0))>=1,25.0))
				check("cars_still_on_verified_underground_layer",race._layer_eligible(local,-1) and race._layer_eligible(remote,-1))
				var finished:bool=await _poll(func()->bool:
					if str(race.entries.get(1,{}).get("status",""))=="finished":local.command=Vector4(0,1,0,0)
					return race.state=="results",60.0)
				check("two_real_physics_drivers_finish_sprint",finished and race.results.size()==2 and race.entries[1].get("status")=="finished" and race.entries[id].get("status")=="finished")
				if finished:print("PHYSICAL_SPRINT_RESULTS ",race.results)
				if not sprint.start_shape.is_empty():check("real_ENet_both_drivers_cross_all_custom_polygons",finished and race.results.size()==2 and race.entries[1].next_gate==sprint.gates.size() and race.entries[id].next_gate==sprint.gates.size())
		local.command=Vector4(0,1,0,0)
		check("guest_received_verified_sprint_results",await _poll(func()->bool:return FileAccess.file_exists(invite+".sprint-done")))
		check("guest_left_private_session_before_host_shutdown",await _poll(func()->bool:return FileAccess.file_exists(invite+".guest-left"),10.0))
	else:
		check("guest_receives_actual_underground_circuit_offer",await _poll(func()->bool:return race.state=="lobby" and race.event_id==CIRCUIT))
		# Bypass button visibility only in the test to challenge the actual
		# host validation with a malicious/incorrect ready request.
		check("guest_at_surface_level_before_ready_rpc",local.can_reach_road_layer(0))
		race._on_ready_pressed()
		_mark(invite+".wrong-ready")
		check("guest_receives_authoritative_underworld_grade",await _poll(func()->bool:return local.can_reach_road_layer(-1) and local.road_contact_id()>=0))
		race._on_ready_pressed()
		check("guest_countdown_stage_contact",await _poll(func()->bool:return race.state=="countdown") and local.can_reach_road_layer(-1) and local.road_contact_id()>=0 and local.external_input)
		check("guest_circuit_green",await _poll(func()->bool:return race.state=="running"))
		check("guest_receives_circuit_dnf_no_finish",await _poll(func()->bool:return race.state=="results") and race.results.is_empty())
		_mark(invite+".circuit-done")
		check("guest_receives_same_layer_sprint",await _poll(func()->bool:return race.state=="lobby" and race.event_id==SPRINT))
		check("guest_sprint_grade_and_pose_corrected",await _poll(func()->bool:return local.can_reach_road_layer(-1) and local.global_position.distance_to(sprint.start*20)<35*20))
		if not sprint.start_shape.is_empty():
			check("guest_observes_polygon_excluded_same_layer_pose",await _poll(func()->bool:return local.can_reach_road_layer(-1) and not race._near_start(local)))
			race._request_ready.rpc_id(1,race.race_id-1,true)
			race._on_ready_pressed()
			_mark(invite+".shape-wrong-ready")
			check("guest_observes_actual_polygon_valid_pose",await _poll(func()->bool:return race._near_start(local)))
		race._on_ready_pressed()
		check("guest_sprint_countdown",await _poll(func()->bool:return race.state=="countdown") and local.can_reach_road_layer(-1) and local.race_grid_owned_by(race))
		var guest_pose:Transform2D=local.global_transform
		var guest_fuel:=local.nitrous_fuel_seconds
		var witness:Dictionary={"ticks":0,"exact":true}
		var guest_green:bool=await _poll(func()->bool:
			if race.state=="countdown":
				witness.ticks+=1
				witness.exact=witness.exact and local.race_grid_owned_by(race) and local.global_transform==guest_pose and local.linear_velocity.is_zero_approx() and local.steering==0.0 and not local.nitrous_active
				local.command=Vector4(1,1,1,1);local.nitrous_requested=true
				# Actual adversarial guest controls; host ignores them while staged.
				net._submit_controls.rpc_id(1,Vector4(1,1,-1,1),true)
			return race.state=="running"
		)
		check("guest_prediction_and_actual_controls_cannot_move_staged_car",witness.ticks>=15 and witness.exact and local.nitrous_fuel_seconds==guest_fuel)
		if check("guest_sprint_green",guest_green and not local.race_grid_locked()):
			local.command=Vector4(1,0,0,0)
			var done:bool=await _poll(func()->bool:
				if str(race.entries.get(session.own_id(),{}).get("status",""))=="finished":local.command=Vector4(0,1,0,0)
				return race.state=="results",60.0)
			check("guest_receives_two_verified_physical_finishers",done and race.results.size()==2 and race.entries.get(session.own_id(),{}).get("status")=="finished")
		local.command=Vector4(0,1,0,0)
		_mark(invite+".sprint-done")
	check("active_manifest_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==pointer_sha)
	session.leave_session()
	game.queue_free()
	await process_frame
	if role=="guest":_mark(invite+".guest-left")
	print("ELEVATED FRIEND RACE WORLD %s: %s" % [role.to_upper(),"PASS" if failures.is_empty() else "FAIL "+str(failures)])
	quit(0 if failures.is_empty() else 1)
