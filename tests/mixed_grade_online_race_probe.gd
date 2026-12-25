extends SceneTree
## Genuine private ENet peers and production World, Vehicle, AuthoredRace,
## OnlineWorld, host gate evaluator and career receipt paths. Fixture mode
## supplies actual contact-verified before/after poses on host-owned cars;
## this is authorization/reconnect proof, not a claim of physical lap speed.
const Publication=preload("res://scripts/world/world_publication.gd")
const Race=preload("res://scripts/network/online_friend_race.gd")
const Mixed=preload("res://scripts/world/mixed_grade_race.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const Authored=preload("res://scripts/world/authored_race.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const Online=preload("res://scripts/network/online_world.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,bool(fixture.get("editor_custom_test_drive",false)),bool(fixture.get("editor_published_world",false)))
class ProbeGame extends Node2D:
	var extra_races:Array=[]
	var vehicle_ownership:VehicleOwnership
	var authored_map_markers:Node
	var pause_menu:Node
	var player_garage:Node
var failures:Array[String]=[]
var role:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,valid:bool)->bool:
	print("%s %s"%["PASS" if valid else "FAIL",label])
	if not valid:failures.append(label)
	return valid
func poll(predicate:Callable,seconds:float=45.0)->bool:
	var end:=Time.get_ticks_msec()+roundi(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()
func mark(path:String)->void:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if f!=null:f.store_string("ready");f.close()
func placed(car:VehicleController2D,point:Vector2,forward:Vector2,layer:int)->bool:
	Grid.teleport(car,Grid.pose(point,forward))
	if layer==0:return car.reconcile_road_contact(-1,0.0)
	var grade:=Objective.contact(car.surface_provider,point,layer)
	return not grade.is_empty() and car.reconcile_road_contact(int(grade.road),float(grade.height_m))
func sample(race:Node,car:VehicleController2D,id:int,gate:Dictionary,from_layer:int,to_layer:int)->bool:
	var forward:Vector2=gate.forward
	var before:Vector2=gate.position-forward*1.5
	var after:Vector2=gate.position+forward*1.5
	if not placed(car,before,forward,from_layer):return false
	# The actual authoritative evaluator samples the previous real grade.
	# A fixture reset only separates probes, not the tested movement step.
	race.entries[id]["prev_position"]=car.global_position
	race._host_evaluate_circuit(.15)
	if not placed(car,after,forward,to_layer):return false
	race._host_evaluate_circuit(.15)
	return true

func finish(session:Node,game:Node,heard:String)->void:
	if is_instance_valid(session):session.leave_session()
	if is_instance_valid(game):game.queue_free()
	await process_frame
	if role=="guest":mark(heard+".guest-left")
	print("MIXED FRIEND RACE WORLD %s: %s"%[role.to_upper(),"PASS" if failures.is_empty() else "FAIL "+str(failures)])
	quit(0 if failures.is_empty() else 1)

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if args.size()!=5 or args[0] not in ["host","guest"] or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		quit(1);return
	role=str(args[0])
	var port:=int(args[1])
	var invite:=str(args[2])
	var fixture_path:=str(args[3])
	var event_id:=str(args[4])
	var pointer_sha:=FileAccess.get_sha256(Publication.MANIFEST)
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if not data is Dictionary:quit(1);return
	var session:=root.get_node("OnlineSession")
	if role=="host":
		if not check("real_private_enet_host",session.host_session("Mixed Host",port,"127.0.0.1")):quit(1);return
		var f:=FileAccess.open(invite,FileAccess.WRITE)
		f.store_string(session.get_invite_code());f.close()
	else:
		if not check("found_invite",await poll(func():return FileAccess.file_exists(invite))):quit(1);return
		if not check("guest_admission",session.join_invite(FileAccess.get_file_as_string(invite),"Mixed Guest")):quit(1);return
	if not check("both_admitted",await poll(func():return session.active and session.players.size()==2)):quit(1);return
	var game:=ProbeGame.new();root.add_child(game)
	var world:=FixtureWorld.new();world.fixture=data;game.add_child(world)
	if not check("actual_world_with_grade",world.initialization_complete and world.has_road_elevation):await finish(session,game,invite);return
	print("Fixture exact SHA ",FileAccess.get_sha256(fixture_path))
	var local:VehicleController2D=Vehicle.instantiate()
	local.surface_provider=world;local.external_input=true
	local.position=Vector2(data.spawn.position[0],data.spawn.position[1])*20
	game.add_child(local);world.vehicle=local
	var wallet:=Economy.new(false);game.vehicle_ownership=wallet
	var model:=Catalog.find_by_id(wallet.active_id)
	if not check("actual_owned_starter_car",Catalog.select(local,model)):await finish(session,game,invite);return
	session.set_local_car(str(model.id))
	var graph:=Network.new();graph.build(world.data,true,false,true)
	for def in world.data.editor_races:
		if str(def.id)!=event_id:continue
		var race_node:=Authored.new()
		race_node.definition=def;race_node.world=world;race_node.player=local;race_node.network=graph;race_node.economy=wallet
		game.add_child(race_node);race_node.set_physics_process(false);race_node.set_process_unhandled_input(false)
		game.extra_races.append(race_node)
	var net:=Online.new();net.local_vehicle=local;net.world=world;game.add_child(net)
	var race:Node=net.friend_race
	if not check("mixed_event_discovered_from_real_canonical_graph",is_instance_valid(race) and race.race_events.has(event_id) and bool(race.race_events[event_id].mixed_grade) and not race.dynamic_race_events.has(event_id)):await finish(session,game,invite);return
	var record:Dictionary=race.race_events[event_id]
	var shaped:bool=record.grid.points[0].has("shape")
	if shaped:
		check("canonical_both_crossover_shapes_and_finish_on_host_guest",record.gates.filter(func(g:Dictionary):return g.has("shape")).size()==3 and record.gates[-1].has("shape") and not record.start_shape.is_empty())
	var bad:Dictionary=record.grid.duplicate(true);bad.race_heat=1
	check("mixed_heat_event_rejected",Race.authored_event_spec(bad,null,world,graph).is_empty())
	bad=record.grid.duplicate(true);bad.competition="drift"
	check("mixed_nonstandard_event_rejected",Race.authored_event_spec(bad,null,world,graph).is_empty())
	bad=record.grid.duplicate(true);bad.mode="sprint"
	check("mixed_sprint_rejected",Race.authored_event_spec(bad,null,world,graph).is_empty())
	bad=record.grid.duplicate(true)
	for p in bad.points:
		if Objective.point_layer(p)>0:p.x=float(p.x)+10000;break
	check("unsupported_mixed_gate_rejected",Race.authored_event_spec(bad,null,world,graph).is_empty())
	var initial:=wallet.balance
	if role=="host":
		if not check("actual_host_owned_peer_car_ready",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):await finish(session,game,invite);return
		var peer:=int(net.peer_cars.keys()[0])
		var remote:VehicleController2D=net.peer_cars[peer]
		var slot:=Race.authored_grid_pose(record.grid,0)
		var opponent:=Race.authored_grid_pose(record.grid,1)
		check("ground_grid_physical_contact",placed(local,Grid.point(slot),Vector2.UP.rotated(Grid.angle(slot)),0) and placed(remote,Grid.point(opponent),Vector2.UP.rotated(Grid.angle(opponent)),0))
		await create_timer(.4).timeout
		race._host_offer()
		if not check("host_opens_mixed_lobby",race.state=="lobby" and race.event_id==event_id and race.dynamic_offer_id.is_empty()):await finish(session,game,invite);return
		if not check("guest_reconnects_before_enrollment",await poll(func():return FileAccess.file_exists(invite+".reconnected") and net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):await finish(session,game,invite);return
		peer=int(net.peer_cars.keys()[0]);remote=net.peer_cars[peer]
		placed(remote,Grid.point(opponent),Vector2.UP.rotated(Grid.angle(opponent)),0)
		mark(invite+".ready")
		if not check("guest_ready_rpc_after_reconnect",await poll(func():return race.entries.has(peer))):await finish(session,game,invite);return
		race._host_start()
		if not check("host_green_on_actual_ground_grid",await poll(func():return race.state=="running")):await finish(session,game,invite);return
		check("real_green_track_contacts",not Mixed.flat_vehicle_contact(world,local).is_empty() and not Mixed.flat_vehicle_contact(world,remote).is_empty())
		if not check("guest_forged_progress_attempted",await poll(func():return FileAccess.file_exists(invite+".forged"))):await finish(session,game,invite);return
		check("forged_rpc_no_checkpoint_or_payout",int(race.entries[peer].next_gate)==0 and wallet.balance==initial)
		# Gate tests use a private host-only pose fixture, not guest control
		# or direct mutation of checkpoint indexes or reward claims.
		race.set_physics_process(false)
		local.set_physics_process(false);remote.set_physics_process(false)
		race.started_ms=Time.get_ticks_msec()-race._minimum_finish_ms()-500
		var wrong_tested:=false
		for lap_index in int(record.laps):
			for index in race.circuit_gates.size():
				var gate:Dictionary=race.circuit_gates[index]
				var layer:=int(gate.road_layer)
				# Test the actual raised crossover where both layer roads support
				# the same physical XY. Fixtures without a gate exactly at the
				# crossing still have a wrong-grade ground sample at an upper gate.
				if layer==1 and not wrong_tested:
					var before:Vector2=gate.position-gate.forward*1.5
					var after:Vector2=gate.position+gate.forward*1.5
					if not Mixed.flat_contact(world,before,0).is_empty() and not Mixed.flat_contact(world,after,0).is_empty():
						check("wrong_level_actual_surface_crossing_samples",sample(race,local,1,gate,0,0))
						check("wrong_level_cannot_progress_or_pay",int(race.entries[1].next_gate)==index and wallet.balance==initial)
						check("previous_wrong_grade_current_correct_samples",sample(race,local,1,gate,0,1))
						check("wrong_prior_layer_cannot_progress",int(race.entries[1].next_gate)==index)
						wrong_tested=true
				if shaped and gate.has("shape") and layer==1:
					# A valid same-deck crossing five metres beside the
					# narrow polygon is not a checkpoint, even though it
					# is on the actual flat road and legacy gate radius.
					var lateral:Vector2=gate.forward.orthogonal()*5.0
					var miss:Dictionary=gate.duplicate(true)
					miss.position=Vector2(gate.position)+lateral
					check("same_deck_physical_polygon_miss_samples",sample(race,local,1,miss,layer,layer))
					check("mixed_polygon_miss_cannot_advance_or_pay",int(race.entries[1].next_gate)==index and wallet.balance==initial)
				# Both host-owned cars must cross each canonical gate on its
				# exact contact layer, in forward order. Evaluate one car at a
				# time while the other remains stationary at a valid track pose.
				if not check("host_gate_%02d_layer_%d"%[index,layer],sample(race,local,1,gate,layer,layer)):await finish(session,game,invite);return
				if not check("guest_gate_%02d_layer_%d"%[index,layer],sample(race,remote,peer,gate,layer,layer)):await finish(session,game,invite);return
				if index<race.circuit_gates.size()-1:
					if not check("ordered_host_verified_gate_%02d"%index,int(race.entries[1].next_gate)==index+1 and int(race.entries[peer].next_gate)==index+1 and wallet.balance==initial):await finish(session,game,invite);return
				elif lap_index<int(record.laps)-1:
					if not check("ordered_lap_wrap",int(race.entries[1].lap)==lap_index+2 and int(race.entries[peer].lap)==lap_index+2 and int(race.entries[1].next_gate)==0 and int(race.entries[peer].next_gate)==0 and wallet.balance==initial):await finish(session,game,invite);return
				# Periodic host state packets are real ENet; yield to receive.
				await process_frame
		check("wrong_grade_crossover_actually_exercised",wrong_tested)
		check("two_host_verified_finishers_real_reward",race.state=="results" and race.results.size()==2 and wallet.balance>initial and wallet.multiplayer_claims.has(session.reward_session_id))
		var awarded:=wallet.balance
		race._award_own_finish()
		check("host_replay_inert",wallet.balance==awarded)
		check("guest_results_and_receipt_confirmed",await poll(func():return FileAccess.file_exists(invite+".receipted")))
		await create_timer(1).timeout
	else:
		if not check("real_lobby_received",await poll(func():return race.state=="lobby" and race.event_id==event_id and race.active_mixed_grade)):await finish(session,game,invite);return
		var scene_before:=game
		session._on_server_disconnected()
		if not check("real_enet_reconnect_same_world",await poll(func():return session.active and not session.reconnecting and is_instance_valid(scene_before))):await finish(session,game,invite);return
		mark(invite+".reconnected")
		if not check("host_ready_after_reconnect",await poll(func():return FileAccess.file_exists(invite+".ready") and race.state=="lobby")):await finish(session,game,invite);return
		race._request_ready.rpc_id(1,race.race_id,true)
		if not check("guest_green_authenticated",await poll(func():return race.state=="running")):await finish(session,game,invite);return
		race._race_progress.rpc_id(1,race.race_id,{session.own_id():999999})
		if shaped:
			# A guest also attempts to inject its own enlarged polygon and
			# pretend a settled result. The authority-only state method
			# rejects the sender at RPC admission; no client shape field is
			# consumed by the real host evaluator.
			race._race_state.rpc_id(1,{"race":race.race_id,"event":event_id,"state":"results","shape":[[-60,-60],[60,-60],[60,60],[-60,60]],"entries":{session.own_id():{"status":"finished","next_gate":999}},"results":[{"id":session.own_id(),"ms":1}]})
		mark(invite+".forged")
		if not check("guest_receives_verified_results_and_receipt",await poll(func():return race.state=="results" and race.results.size()==2 and wallet.balance>initial)):await finish(session,game,invite);return
		var awarded:=wallet.balance
		race._award_own_finish()
		check("guest_replay_inert",wallet.balance==awarded and wallet.multiplayer_claims.has(session.reward_session_id))
		var nonce:String=session.reward_session_id
		session._on_server_disconnected()
		check("real_enet_reconnect_after_verified_finish",await poll(func():return session.active and not session.reconnecting and session.reward_session_id==nonce and race.state=="results"))
		await create_timer(.5).timeout
		race._award_own_finish()
		check("reconnected_receipt_cannot_duplicate",wallet.balance==awarded and wallet.multiplayer_claims.has(nonce))
		mark(invite+".receipted")
	check("active_manifest_unchanged",FileAccess.get_sha256(Publication.MANIFEST)==pointer_sha)
	await finish(session,game,invite)
