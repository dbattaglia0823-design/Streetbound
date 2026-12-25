extends SceneTree
## Two independent Godot processes run the full Testing Map gameplay world.
## Verifies that the host's new sequenced RPC actually arrives at the guest.
const Police = preload("res://scripts/world/police_pursuit.gd")
const Damage = preload("res://scripts/vehicle/vehicle_damage.gd")
const Lamps = preload("res://scripts/visual/vehicle_lights.gd")
const PORT := 28283
const GUEST_EQUIPMENT:=[
	["up-1","engine-street-rare",2,7519],
	["up-2","transmission-track-rare",1,2816],
	["up-3","bm-bumper-reinforced",0,0]
]
const INVITE_FILE := "user://streetbound_network_world_28283.txt"
const POLL_SECONDS := 0.06
const MAX_POLLS := 380
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures.append(label)

func _poll_until(predicate: Callable) -> bool:
	for frame in MAX_POLLS:
		if predicate.call():
			return true
		await create_timer(POLL_SECONDS).timeout
	return predicate.call()

func _world_ready() -> bool:
	return current_scene != null and current_scene.get("online_world") != null

func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty() or not str(args[0]) in ["host", "guest"]:
		push_error("Usage: -- host or -- guest")
		quit(1)
		return
	var role := str(args[0])
	var session: Node = root.get_node_or_null("OnlineSession")
	if session == null:
		check("online_session_autoload_exists", false)
		quit(1)
		return
	if role == "host":
		check("hosting_real_authoritative_game_on_loopback",
			session.host_session("Latency Host", PORT))
		if not session.active:
			quit(1)
			return
		var invitation := FileAccess.open(INVITE_FILE, FileAccess.WRITE)
		check("host_provides_one_time_test_invitation", invitation != null)
		if invitation == null:
			quit(1)
			return
		invitation.store_string(session.get_invite_code())
		invitation.close()
	else:
		var available: bool = await _poll_until(func() -> bool:
			return FileAccess.file_exists(INVITE_FILE))
		check("guest_finds_live_temporary_game", available)
		if not available:
			quit(1)
			return
		check("guest_starts_real_enet_session",
			session.join_invite(FileAccess.get_file_as_string(INVITE_FILE),
				"Latency Guest"))
		var accepted: bool = await _poll_until(func() -> bool:
			return session.active and session.players.size() == 2)
		check("guest_accepted_by_player_host", accepted)
		if not accepted:
			quit(1)
			return
	# In-memory pre-join spec exercises admission without writing either wallet.
	if role=="guest":
		var loan:=preload("res://scripts/vehicle/vehicle_ownership.gd").new(false)
		loan.car_xp[loan.active_id]=100000
		loan.underground_reputation=500
		for item in GUEST_EQUIPMENT:
			loan.upgrade_inventory.append({"uid":item[0],"template":item[1],"roll_version":item[2],"roll_seed":item[3]})
			check("guest_owns_tuned_copy_"+item[0],loan.install_part(loan.active_id,item[0])=="installed")
		loan.workshop.paint[loan.active_id]=1
		session.set_local_car(loan.active_id,loan)
	check("real_game_world_scene_loads",
		change_scene_to_file("res://scenes/main.tscn") == OK)
	var initialized: bool = await _poll_until(_world_ready)
	check("real_world_replication_node_exists", initialized)
	if initialized:
		var world: Node = current_scene.get("online_world")
		var map_hud:Node=get_first_node_in_group("streetbound_world_map_hud")
		check("online_minimap_tracks_this_clients_local_vehicle",is_instance_valid(map_hud) and map_hud.vehicle==world.local_vehicle and world.local_vehicle==current_scene.get("vehicle"))
		if role == "host":
			var peer_ready: bool = await _poll_until(func() -> bool:
				return session.world_ready_peers.size() == 1)
			check("host_receives_guest_world_ready", peer_ready)
			if peer_ready:
				var identity:int=session.world_ready_peers.keys()[0]
				var received:Dictionary=session.players[identity]
				check("guest_roll_reconstructed_by_host",received.get("spec",[])==GUEST_EQUIPMENT and received.get("paint",0)==1)
				var peer:VehicleController2D=world.peer_cars[identity]
				const catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
				var expected:=catalog.make_configuration(catalog.find_by_id(received.car_id))
				UpgradeParts.apply_to_config(expected,UpgradeParts.spec_parts(GUEST_EQUIPMENT))
				check("host_simulates_confirmed_tune",is_equal_approx(peer.config.engine_power_kw,expected.engine_power_kw))
				check("host_rebuilds_legacy_gearbox_and_fixed_bumper",peer.config.final_drive==expected.final_drive and peer.config.mass_kg==expected.mass_kg and peer.config.impact_damage_factor==expected.impact_damage_factor)
				# Deliberately move off the noon default. The client must learn
				# both values through the authoritative snapshot stream.
				world.sky_seconds=79200.0
				(world.world as MorrowCoast).set_rain_intensity(.62)
				# Use the actual input seam and host's 120 Hz car physics.
				var host_vehicle: VehicleController2D = current_scene.get("vehicle") as VehicleController2D
				# Isolate the snapshot seam from map-specific safe-spawn availability.
				# A real model and controller are sent over the existing ENet RPC.
				var police: Node2D = world.get("shared_police")
				check("host_has_authoritative_police", is_instance_valid(police))
				if is_instance_valid(police):
					police.set("wanted_level",3)
					police.set_physics_process(false)
					var model: Dictionary = Police.vehicle_pool(3)[0]
					check("host_creates_real_police_snapshot_fixture", police.call("_attach_responder",model,Transform2D(0.0,host_vehicle.global_position+Vector2(1200,1200))))
					var entries: Array = police.get("units")
					if not entries.is_empty():
						entries[0]["driver"].set_physics_process(false)
					var officer:VehicleController2D=entries[0]["car"]
					officer.set_physics_process(false)
					var condition:RefCounted=entries[0]["damage"]
					var hp:float=condition.current_health_points()
					officer.damage_contact.emit(29.9*Damage.MPS_PER_MPH,officer.global_position,Vector2.UP,Vector2.ZERO)
					check("host_police_subthreshold_contact_no_damage",condition.current_health_points()==hp)
					officer.damage_contact.emit(60.0*Damage.MPS_PER_MPH,officer.global_position,Vector2.UP,Vector2.ZERO)
					check("host_police_fast_contact_applies_shared_damage",is_equal_approx(hp-condition.current_health_points(),167.0))
					check("online_player_integrity_remains_disabled",current_scene.get("vehicle_damage_service")==null)
				host_vehicle.external_input = true
				host_vehicle.command = Vector4(0.6, 0.0, 0.0, 0.0)
				await create_timer(2.5).timeout
				host_vehicle.command = Vector4(0.0, 0.0, 0.0, 1.0)
			var disconnected: bool = await _poll_until(func() -> bool:
				return session.disconnected_since.size() == 1)
			check("host_reserves_disconnected_driver_car", disconnected and
				session.players.size() == 2 and world.peer_cars.size() == 1)
			for id in session.disconnected_since:
				session.disconnected_since[id] = Time.get_ticks_msec() - \
					session.RECONNECT_GRACE_MS - 1
			session.expire_disconnected_players(Time.get_ticks_msec())
			check("expired_driver_is_cleaned_up", session.players.size() == 1)
		else:
			var received: bool = await _poll_until(func() -> bool:
				return int(world._last_received_sequence) >= 6 and \
					world.targets.has(session.own_id()) and \
					world.peer_cars.has(1))
			check("guest_receives_ordered_authoritative_car_snapshots", received)
			if received and is_instance_valid(map_hud):
				map_hud._process(0.0)
				check("guest_minimap_uses_local_corrected_pose_not_remote_host",map_hud.mini_view.center_m.distance_to(world.local_vehicle.global_position/20.0)<.01 and map_hud.mini_view.cursor.position.distance_to(map_hud.mini_view.custom_minimum_size*.5)<.01)
			if received:
				var previous: int = int(world._last_received_sequence)
				await create_timer(0.8).timeout
				check("guest_receives_host_night_and_rain",float(world.sky_seconds)>=79200.0 and is_equal_approx((world.world as MorrowCoast).rain_intensity,.62) and current_scene.has_node("WorldDaylight"))
				check("authoritative_snapshot_sequence_increases_over_time",
					int(world._last_received_sequence) > previous + 2)
				check("remote_host_is_smoothed_from_bounded_history",
					world.histories.has(1) and
					(world.histories[1] as Array).size() >= 2 and
					(world.histories[1] as Array).size() <= 7)
			var police_received: bool = await _poll_until(func() -> bool:
				for id in world.police_replicas:
					if str(id).begins_with("u"):
						return true
				return false)
			check("guest_receives_host_pursuit_vehicle", police_received)
			if police_received:
				for id in world.police_replicas:
					if not str(id).begins_with("u"):
						continue
					var unit := world.police_replicas[id] as VehicleController2D
					check("guest_police_is_render_only_with_emergency_effects", not unit.is_physics_processing() and unit.collision_layer == 0 and unit.has_node("EmergencyEffects"))
					var synced:bool=await _poll_until(func()->bool:
						var smoke:=unit.get_node_or_null("RemoteDamageSmoke")
						return is_instance_valid(smoke) and float(smoke.get("engine_health"))<100.0)
					check("guest_displays_host_authoritative_damage_percentage",synced)
					break
			if received:
				var remote:VehicleController2D=world.peer_cars[1]
				var remote_lamps:Node=remote.get_node_or_null("RearLights")
				var layout:=Lamps.fitted_layout(remote)
				check("guest_remote_lamps_fit_actual_source",is_instance_valid(remote_lamps) and layout.source_calibrated and layout.front_calibrated and layout.rear_calibrated and Lamps.points_for(remote,true)==Lamps._points(layout.front) and Lamps.points_for(remote,false)==Lamps._points(layout.rear))
				var braking_received:bool=await _poll_until(func()->bool:
					var state:Array=world.peer_light_states.get(1,[])
					return state.size()==2 and bool(state[0]) and not bool(state[1]) and remote.brake>.12)
				check("guest_receives_authoritative_host_brake_lamp",braking_received)
			var metrics_present: bool = await _poll_until(func() -> bool:
				return int(session.network_stats().get("rtt_ms", 0)) > 0)
			check("guest_reads_real_network_rtt", metrics_present)
			check("quality_overlay_exposes_live_rtt",
				world.quality_label != null and
				str(world.quality_label.text).contains("RTT"))
	session.leave_session()
	if role == "host" and FileAccess.file_exists(INVITE_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(INVITE_FILE))
	paused = false
	print("LOW LATENCY WORLD %s: %s" % [
		role.to_upper(), "PASS" if failures.is_empty() else
		"FAIL " + str(failures)])
	quit(0 if failures.is_empty() else 1)
