extends SceneTree
## Real two-peer ENet with the production host remote vehicle controller and
## AmbientTraffic. Both peers load the immutable compiler-produced fixture.
## Only initial placement is scripted; normal host physics drives every tick.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Flow=preload("res://scripts/world/traffic_flow.gd")
const Car=preload("res://scripts/world/traffic_car.gd")
const Online=preload("res://scripts/network/online_world.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
const PPM:=20.0
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)
class ProbeGame extends Node2D:
	var extra_races:Array=[]
	var vehicle_ownership:VehicleOwnership
	var authored_map_markers:Node
	var pause_menu:Node
	var player_garage:Node
var failures:Array[String]=[]
var role:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,valid:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if valid else "FAIL",label,detail]);if not valid:failures.append(label)
	return valid
func poll(predicate:Callable,seconds:=45.0)->bool:
	var end:=Time.get_ticks_msec()+roundi(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()
func mark(path:String)->void:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if f!=null:f.store_string("ready");f.close()
func finish(session:Node,game:Node,invite:String)->void:
	if is_instance_valid(session):session.leave_session()
	if is_instance_valid(game):game.queue_free()
	await process_frame
	if role=="guest":mark(invite+".left")
	print("AMBIENT AFK ONLINE %s: %s"%[role.to_upper(),"PASS" if failures.is_empty() else str(failures)]);quit(0 if failures.is_empty() else 1)
func _run()->void:
	var args:=OS.get_cmdline_user_args();var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if args.size()!=4 or args[0] not in ["host","guest"] or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	role=args[0];var port:=int(args[1]);var invite:=args[2];var fixture_path:=args[3]
	var manifest:=FileAccess.get_sha256(Publication.MANIFEST)
	var session:=root.get_node("OnlineSession")
	if role=="host":
		if not check("private_real_enet_host",session.host_session("AFK Host",port,"127.0.0.1")):quit(1);return
		var file:=FileAccess.open(invite,FileAccess.WRITE);file.store_string(session.get_invite_code());file.close()
	else:
		if not check("private_invite",await poll(func():return FileAccess.file_exists(invite))):quit(1);return
		if not check("join_enet",session.join_invite(FileAccess.get_file_as_string(invite),"AFK Guest")):quit(1);return
	if not check("two_admitted_peers",await poll(func():return session.active and session.players.size()==2)):quit(1);return
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	var game:=ProbeGame.new();root.add_child(game)
	var world:=FixtureWorld.new();world.fixture=data;game.add_child(world)
	if not check("same_actual_baked_world",world.initialization_complete,FileAccess.get_sha256(fixture_path)):await finish(session,game,invite);return
	var local:VehicleController2D=Vehicle.instantiate();local.surface_provider=world;local.external_input=true;local.position=Vector2(400,250)*PPM;game.add_child(local);world.vehicle=local
	var owner:=Economy.new(false);game.vehicle_ownership=owner
	if not check("actual_starter",Catalog.select(local,Catalog.find_by_id(owner.active_id))):await finish(session,game,invite);return
	session.set_local_car(owner.active_id)
	var flow:=Node2D.new();flow.set_script(Flow);flow.world=world;flow.player=local;flow.enabled=false;flow.maximum_vehicles=0;world.add_child(flow)
	var net:=Online.new();net.local_vehicle=local;net.world=world;game.add_child(net)
	if not check("host_owned_admitted_remote_ready",await poll(func():return net.peer_cars.size()==1 and (role=="guest" or session.world_ready_peers.size()==1))):await finish(session,game,invite);return
	if role=="host":
		var id:=int(net.peer_cars.keys()[0]);var remote:VehicleController2D=net.peer_cars[id]
		check("real_remote_not_player_group_but_discovered",not remote.is_in_group("player_vehicle") and remote.is_physics_processing() and flow._player_vehicles().has(remote))
		var edge:=-1
		for row in flow.network.edges:
			if not bool(row.connector) and int(row.road)==0 and int(row.direction)==1 and int(row.lane)==1:edge=int(row.id);break
		if not check("valid_multilane_road",edge>=0):await finish(session,game,invite);return
		var start:Dictionary=flow.network.point_on_edge(edge,PPM*70.0);var stopped:Dictionary=flow.network.point_on_edge(edge,PPM*112.0)
		Grid.teleport(remote,Grid.pose(Vector2(stopped.position)/PPM,stopped.tangent));remote.reconcile_road_contact(-1,0.0);remote.command=Vector4.ZERO
		world.stream_at(remote.position)
		var body:=CharacterBody2D.new();body.set_script(Car);body.position=start.position;body.rotation=float(start.angle);flow.add_child(body);body.set_lane_grade(world,0,0.0,false)
		var agent:Dictionary={"uid":1,"node":body,"edge":edge,"progress":PPM*70.0,"speed":PPM*10.0,"cruise":PPM*10.0,"next":-2,"stop_wait":0.0,"stop_done":false};flow.agents.append(agent)
		mark(invite+".placed")
		if not check("guest_receives_authoritative_idle_pose",await poll(func():return FileAccess.file_exists(invite+".idle"))):await finish(session,game,invite);return
		var began:=false;var done:=false;var safe:=true;var max_offset:=0.0
		for tick in 1000:
			await physics_frame
			if not flow._tick_agent(0,1.0/60.0):break
			var center:Dictionary=flow.network.point_on_edge(int(agent.edge),float(agent.progress))
			max_offset=maxf(max_offset,body.position.distance_to(Vector2(center.position))/PPM)
			began=began or not agent.get("bypass",{}).is_empty()
			safe=safe and not body.recovering and remote.position.distance_to(Vector2(stopped.position))<PPM*.2 and remote.linear_velocity.length()<.2
			done=float(agent.progress)/PPM>120.0 and agent.get("bypass",{}).is_empty()
			if done:break
		check("native_traffic_passes_actual_host_owned_afk_guest",began and done and safe and max_offset>2.5,{"progress_m":float(agent.progress)/PPM,"lateral_m":max_offset,"safe":safe})
		# Retain the real admitted, idle guest and start a second car at
		# its normal stopped following gap. It must recover without forcing
		# any change of guest pose or collision ownership.
		flow.clear_traffic();await physics_frame;await physics_frame
		var close:Dictionary=flow.network.point_on_edge(edge,PPM*103.5)
		body=CharacterBody2D.new();body.set_script(Car);body.position=close.position;body.rotation=float(close.angle);flow.add_child(body);body.set_lane_grade(world,0,0.0,false)
		agent={"uid":2,"node":body,"edge":edge,"progress":PPM*103.5,"speed":0.0,"cruise":PPM*10.0,"next":-2,"stop_wait":0.0,"stop_done":false}
		flow.agents.append(agent)
		began=false;done=false;safe=true;max_offset=0.0
		for tick in 1200:
			await physics_frame
			if not flow._tick_agent(0,1.0/60.0):break
			var center:Dictionary=flow.network.point_on_edge(int(agent.edge),float(agent.progress))
			max_offset=maxf(max_offset,body.position.distance_to(Vector2(center.position))/PPM)
			began=began or bool(agent.get("bypass",{}).get("tight",false))
			safe=safe and not body.recovering and remote.position.distance_to(Vector2(stopped.position))<PPM*.2 and remote.linear_velocity.length()<.2
			done=float(agent.progress)/PPM>120.0 and agent.get("bypass",{}).is_empty()
			if done:break
		check("native_traffic_recovers_tight_queue_behind_real_idle_guest",began and done and safe and max_offset>2.5,{"progress_m":float(agent.progress)/PPM,"lateral_m":max_offset,"safe":safe})
		mark(invite+".done")
		check("guest_observed_and_left",await poll(func():return FileAccess.file_exists(invite+".left")))
	else:
		var replica:VehicleController2D=net.peer_cars.values()[0]
		check("client_replica_not_authoritative_obstacle",not flow._player_vehicles().has(replica))
		if not check("guest_placed",await poll(func():return FileAccess.file_exists(invite+".placed"))):await finish(session,game,invite);return
		if not check("received_host_pose",await poll(func():return local.position.y/PPM>200 and local.position.y/PPM<210 and local.position.x/PPM>200 and local.position.x/PPM<300)):await finish(session,game,invite);return
		var at:=local.position;mark(invite+".idle")
		check("guest_receives_no_forced_push_or_movement",await poll(func():return FileAccess.file_exists(invite+".done")) and local.position.distance_to(at)<PPM*.2 and local.linear_velocity.length()<.2)
	check("default_manifest_unchanged",manifest==FileAccess.get_sha256(Publication.MANIFEST))
	await finish(session,game,invite)
