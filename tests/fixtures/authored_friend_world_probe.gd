extends SceneTree
## Shared actual authored-race probe on two real Godot ENet processes.
## Covers world verification, authored event discovery, stage, green and DNF.
const Grid = preload("res://scripts/world/race_start_grid.gd")
const Publication = preload("res://scripts/world/world_publication.gd")
func scenario() -> Dictionary:
	return {"port":28431,"invite":"user://streetbound_published_online_28431.txt","id":"race-0","label":"PUBLISHED ONLINE WORLD","kind":"street","count":1}
const POLL_SECONDS := 0.06
const MAX_POLLS := 600
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL",label])
	if not condition:
		failures.append(label)

func _poll(predicate: Callable) -> bool:
	for _i in MAX_POLLS:
		if predicate.call():
			return true
		await create_timer(POLL_SECONDS).timeout
	return predicate.call()

func _loaded() -> bool:
	return current_scene != null and current_scene.get("online_world") != null

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or str(args[0]) not in ["host","guest"]:
		quit(1)
		return
	var role: String = str(args[0])
	var case: Dictionary=scenario()
	var invite: String=str(case.invite)
	var witness_path:=invite+".guest-result"
	var race_id: String=str(case.id)
	var expected_kind: String=str(case.kind)
	var session: Node = root.get_node_or_null("OnlineSession")
	check("map_builder_world_published_in_game",
		bool(Publication.current().get("published",false)))
	if role == "host":
		if FileAccess.file_exists(witness_path):DirAccess.remove_absolute(ProjectSettings.globalize_path(witness_path))
		check("host_can_open_published_world_private_lobby",
			session.host_session("Published Host",int(case.port)))
		var file := FileAccess.open(invite, FileAccess.WRITE)
		check("published_world_invite_file_created",file!=null)
		if file == null:
			quit(1)
			return
		file.store_string(session.get_invite_code())
		file.close()
	else:
		var invite_exists: bool = await _poll(func()->bool:
			return FileAccess.file_exists(invite))
		check("guest_finds_published_world_lobby",invite_exists)
		if not invite_exists:
			quit(1)
			return
		check("guest_submits_same_published_map_invite",
			session.join_invite(FileAccess.get_file_as_string(invite),"Published Guest"))
		var admitted: bool = await _poll(func()->bool:
			return session.active and session.players.size()==2)
		check("guest_passes_matching_archive_hash_admission",admitted)
		if not admitted:
			quit(1)
			return
	check("session_remembers_published_world_sha256",
		session.world_identity.get("id","")==Publication.current().id and
		str(session.world_identity.get("sha256","")).length()==64)
	check("published_world_enters_real_game",change_scene_to_file("res://scenes/main.tscn")==OK)
	var loaded: bool = await _poll(_loaded)
	check("online_replication_runs_on_published_world",loaded)
	if not loaded:
		quit(1)
		return
	var game: Node = current_scene
	var hud:Node=game.race_results_hud
	var verify_countdown:bool="--countdown-hud" in args
	var countdown_hud:Node=game.get("race_countdown_hud") as Node if verify_countdown else null
	if verify_countdown:check("actual_main_countdown_hud_initially_hidden",is_instance_valid(countdown_hud) and not countdown_hud.card_visible())
	var wallet:VehicleOwnership=game.vehicle_ownership
	var balance:=wallet.balance
	check("initial_result_card_hidden",is_instance_valid(hud) and not hud.panel.visible and hud.current.is_empty())
	var net = game.get("online_world")
	var race = net.get("friend_race")
	var authored: Array = game.get("extra_races")
	# Current-map probes must follow the verified archive as its author adds
	# races, while retaining an exact fixed size for generated fixtures.
	var archive:Variant=JSON.parse_string(FileAccess.get_file_as_string(str(Publication.current().archive)))
	var expected_ids:Array=[]
	if archive is Dictionary:
		for definition in archive.get("editor_races",[]):expected_ids.append(str(definition.id))
	var actual_ids:Array=authored.map(func(node):return str(node.definition.id))
	expected_ids.sort();actual_ids.sort()
	var exact_catalog:bool=not expected_ids.is_empty() and actual_ids==expected_ids and expected_ids.has(race_id)
	if case.has("count"):exact_catalog=exact_catalog and expected_ids.size()==int(case.count)
	check("map_has_only_authored_races",
		game.published_game_world and game.drag_race==null and
		game.circuit_race==null and game.street_race==null and
		game.ground.loaded_archive_sha==str(session.world_identity.sha256) and exact_catalog)
	check("race_catalog_discovers_published_sprint",
		race != null and race.available and race.race_events.has(race_id) and
		race.race_events[race_id].get("kind","")==expected_kind)
	check("local_payout_race_is_disabled_when_online",
		exact_catalog and authored.all(func(node):return not node.is_physics_processing() and not node.is_processing_unhandled_input()))
	if race==null or not race.race_events.has(race_id):
		quit(1)
		return
	var event: Dictionary = race.race_events[race_id]
	var start: Vector2 = event["start"]
	var heading: Vector2 = event["direction"]
	if role=="host":
		var joined: bool = await _poll(func()->bool:
			return session.world_ready_peers.size()==1 and net.peer_cars.size()==1)
		check("published_world_host_owns_guest_physics_car",joined)
		if joined:
			var id: int = int(net.peer_cars.keys()[0])
			var local: VehicleController2D = game.get("vehicle")
			var remote: VehicleController2D = net.peer_cars[id]
			Grid.teleport(local,Grid.pose(start,-heading))
			Grid.teleport(remote,Grid.pose(start + heading * 3.0,-heading))
			race._host_offer()
			check("host_offers_authored_event_by_stable_id",
				race.state=="lobby" and race.event_id==race_id and
				race.event_kind==expected_kind)
			var ready: bool = await _poll(func()->bool:
				return race.entries.has(id) and bool(race.entries[id].get("ready",false)))
			check("guest_joins_map_builder_start_zone",ready)
			if ready:
				race._host_start()
				check("map_builder_grid_stages_real_cars",
					race.state=="countdown" and
					race._countdown_slots.get(id,{}) is Dictionary and
					race.input_locked(id) and local.race_grid_owned_by(race) and remote.race_grid_owned_by(race))
				if verify_countdown:
					check("actual_main_host_countdown_card_before_green",await _poll(func()->bool:return countdown_hud.card_visible() and countdown_hud.number.text in ["READY","3","2","1"]) and race.state=="countdown" and local.race_grid_locked())
				var running: bool = await _poll(func()->bool:
					return race.state=="running")
				check("host_transitions_authoritative_authored_green",running and not local.race_grid_locked() and not remote.race_grid_locked())
				if running:
					if verify_countdown:check("actual_main_host_GO_only_after_green",await _poll(func()->bool:return countdown_hud.card_visible() and countdown_hud.number.text=="GO") and race.state=="running" and not local.race_grid_locked())
					check("cannot_finish_custom_sprint_without_first_gate",
						race.results.is_empty() and
						int(race.entries[id].get("next_gate",-1))==0)
					await create_timer(1.4).timeout
					race.started_ms = Time.get_ticks_msec() - race.active_time_limit_ms - 1
					var complete: bool = await _poll(func()->bool:
						return race.state=="results")
					check("custom_finish_requires_checkpoint_chain",
						complete and race.results.is_empty() and
						str(race.entries[id].get("status",""))=="dnf")
					check("host_DNF_card_no_unearned_rewards",hud.panel.visible and hud.current.get("phase")=="final" and hud.current.get("outcome")=="DNF" and not hud.current.get("settled",true) and hud.current.get("cash",-1)==0 and hud.current.get("player_xp",-1)==0 and hud.current.get("car_xp",-1)==0 and hud.current.get("part",{})=={} and hud.loot_name.text=="NO PART EARNED" and wallet.balance==balance)
			# Keep the real transport alive until the guest has observed the
			# authoritative finish. A fixed two-second teardown can race a
			# loaded client and discard queued reliable state packets.
			check("guest_observed_real_result_before_host_leaves",await _poll(func()->bool:return FileAccess.file_exists(witness_path)))
	else:
		var local: VehicleController2D = game.get("vehicle")
		Grid.teleport(local,Grid.pose(start + heading*3.0,heading))
		await create_timer(1.0).timeout
		var offered: bool = await _poll(func()->bool:
			return race.state=="lobby" and race.event_id==race_id)
		check("guest_receives_published_event_id",offered)
		if offered:
			var race_number:int=race.race_id
			var own_id:=int(session.own_id())
			var observed:Dictionary={}
			var phases:Array[String]=[]
			var stall:bool="--stall-client-countdown" in args
			# Observe the actual applied reliable snapshots before READY.
			# A slow frame can apply countdown and green in one deferred
			# batch; checking only the current state after a timer yield
			# loses real grid/input transitions.
			race.authoritative_state_applied.connect(func(number:int,phase:String)->void:
				if number!=race_number:return
				if phase=="lobby" and stall and not observed.has("stall") and bool(race.entries.get(own_id,{}).get("ready",false)):
					observed.stall=true
					print("CLIENT COUNTDOWN DIAGNOSTIC: deliberately delay polling after host accepts READY")
					OS.delay_msec(5100)
				if phase not in ["countdown","running","results"] or observed.has(phase):return
				phases.append(phase)
				if phase=="countdown":
					var ids:Array=race.entries.keys();ids.sort()
					var pose:Dictionary=race.authored_grid_pose(race.active_grid,ids.find(own_id)) if ids.has(own_id) else {}
					var error_m:=local.position.distance_to(Grid.point(pose)*20.0)/20.0 if not pose.is_empty() else INF
					var yaw_error:=absf(angle_difference(local.rotation,Grid.angle(pose))) if not pose.is_empty() else INF
					observed[phase]=local.external_input and race.input_locked(own_id) and local.race_grid_owned_by(race) and error_m<.10 and yaw_error<.02
					print("CLIENT APPLIED COUNTDOWN grid_error_m=",error_m," yaw_error_rad=",yaw_error," input_locked=",local.external_input and race.input_locked(own_id))
				elif phase=="running":
					observed[phase]=race.entries.has(own_id) and str(race.entries[own_id].get("status",""))=="racing" and not race.input_locked(own_id) and not local.race_grid_locked()
				else:
					observed[phase]=race.results.is_empty() and race.entries.size()==2 and str(race.entries.get(own_id,{}).get("status",""))=="dnf"
					observed["dnf_card"]=hud.current.get("phase")=="final" and hud.current.get("outcome")=="DNF" and not hud.current.get("settled",true) and hud.current.get("cash",-1)==0 and hud.current.get("player_xp",-1)==0 and hud.current.get("car_xp",-1)==0 and hud.current.get("part",{})=={} and hud.loot_name.text=="NO PART EARNED" and wallet.balance==balance
					if not observed["dnf_card"]:print("DNF HUD DIAGNOSTIC visible=",hud.panel.visible," current=",hud.current," loot=",hud.loot_name.text," wallet=",wallet.balance," expected=",balance)
			)
			race._on_ready_pressed()
			if verify_countdown:
				check("actual_main_guest_card_before_green",await _poll(func()->bool:return countdown_hud.card_visible() and countdown_hud.number.text in ["READY","3","2","1"]) and race.state=="countdown" and local.race_grid_locked())
				# A deliberately expired visual clock must display WAIT, not
				# advance real countdown physics or show an unauthorized GO.
				race._client_countdown_end_ms=Time.get_ticks_msec()-1
				check("actual_main_guest_expired_estimate_waits_physically_locked",await _poll(func()->bool:return countdown_hud.card_visible() and countdown_hud.number.text=="WAIT") and race.state=="countdown" and local.race_grid_locked())
				check("actual_main_guest_GO_only_after_authoritative_release",await _poll(func()->bool:return countdown_hud.card_visible() and countdown_hud.number.text=="GO") and race.state=="running" and not local.race_grid_locked())
			var all_received:=await _poll(func()->bool:return observed.has("results"))
			check("guest_sees_authored_grid_and_shared_countdown",bool(observed.get("countdown",false)))
			check("guest_receives_authoritative_start",bool(observed.get("running",false)))
			check("guest_receives_host_validated_custom_results",all_received and bool(observed.get("results",false)))
			check("guest_applied_countdown_green_results_in_order",phases==["countdown","running","results"])
			# Reliable GO and results may be applied in one stalled-client frame.
			# The intentional GO overlay keeps a valid final card hidden until
			# that brief visual transition finishes. Require both the exact
			# receipt at authoritative application and actual visible DNF UI.
			var dnf_appeared:=false
			for frame_wait in range(40):
				if hud.panel.visible and hud.current.get("phase")=="final" and hud.current.get("outcome")=="DNF":
					dnf_appeared=true;break
				await create_timer(POLL_SECONDS).timeout
			check("guest_DNF_card_no_unearned_rewards",bool(observed.get("dnf_card",false)) and dnf_appeared and wallet.balance==balance)
			if stall:check("deliberate_delayed_client_exercised",bool(observed.get("stall",false)))
			# The host still owns every result; this test-only file confirms
			# transport observation, not a game request or payout authority.
			if all_received:
				var witness:=FileAccess.open(witness_path,FileAccess.WRITE)
				if witness!=null:witness.store_string("observed");witness.close()

	session.leave_session()
	if role=="host" and FileAccess.file_exists(invite):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(invite))
	if role=="host" and FileAccess.file_exists(witness_path):DirAccess.remove_absolute(ProjectSettings.globalize_path(witness_path))
	paused=false
	print("%s %s: %s" % [str(case.label),role.to_upper(),
		"PASS" if failures.is_empty() else "FAIL "+str(failures)])
	quit(0 if failures.is_empty() else 1)
