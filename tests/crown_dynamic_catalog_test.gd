extends SceneTree
## Native candidate qualification: verify the dynamic route's real directed
## pavement/grid and each exact canonical robbery leg/interaction before opt-in.
## No payout, claim or career mutation here; actual SP/ENet tests separately
## verify the start/settle authority and reward paths.
const Pub=preload("res://scripts/world/world_publication.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Race=preload("res://scripts/network/online_friend_race.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Director=preload("res://scripts/world/dynamic_events.gd")
const View=preload("res://scripts/ui/dynamic_event_view.gd")
const LivingRules=preload("res://scripts/world/living_world_rules.gd")
const CANDIDATE_RACES=["race-ch-downtown-circuit","race-ch-harbor-sprint","race-ch-coastal-sprint"]
const CONTACT="marker-crown-market-contact"
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func point(marker:Dictionary)->Vector2:
	return Vector2(float(marker.x),float(marker.y))
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/active-world.json"))
	if not check("exact_published_crown",manifest==JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json")) and Pub.current().id==Bonus.CROWN_WORLD_ID):quit(1);return
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(35)
	var world:Node2D=game.ground
	var car:VehicleController2D=game.vehicle
	var wallet:VehicleOwnership=game.vehicle_ownership
	var contracts:Node=game.driving_contracts
	var events:Node=game.dynamic_events
	car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic")
	traffic.enabled=false;traffic.clear_traffic()
	game.police_pursuit.set_physics_process(false)
	contracts.set_physics_process(false)
	var valid_races:Array[String]=[]
	for race in game.extra_races:
		var id:=str(race.definition.id)
		if id not in CANDIDATE_RACES:continue
		var nav:=Navigation.new()
		var route:PackedVector2Array=race.preview_course()
		nav.setup(route,str(race.definition.mode)=="circuit")
		var record:=Race.dynamic_event_spec(race.definition,nav,world)
		print("RACE QUALIFICATION ",id," verified=",not record.is_empty()," points=",route.size()," metres=",nav.length_m," base_heat=",race.definition.get("race_heat",0))
		if not record.is_empty():valid_races.append(id)
		else:
			var base:Dictionary=Race.authored_event_spec(race.definition,nav,world)
			print("RACE BASE ",id," ",not base.is_empty())
			for i in range(1,route.size()):
				var a:=route[i-1];var b:=route[i]
				var samples:=maxi(1,ceili(a.distance_to(b)/Race.ROUTE_CHECK_SPACING_M))
				var bad:=false
				for k in samples:
					var p:=a.lerp(b,float(k)/samples)
					if not Race.dynamic_ground_paved(world,p):
						print("RACE PATH FAIL ",id," ",p," surface ",world.surface_at(p*20.0));bad=true;break
				if bad:break
			var poses:Array[Dictionary]=[]
			for i in 4:
				var pose:Dictionary=Race.authored_grid_pose(race.definition,i)
				if pose.is_empty():print("RACE GRID MISSING ",id," ",i);continue
				for old in poses:
					if not Grid.separated(old,pose):print("RACE GRID OVERLAP ",id," ",i)
				poses.append(pose)
				var center:=Grid.point(pose)
				var forward:=Vector2.UP.rotated(Grid.angle(pose))
				for depth in [-2.5,0.0,2.5]:
					for width in [-1.2,0.0,1.2]:
						var p:Vector2=center+forward*depth+forward.orthogonal()*width
						if not Race.dynamic_ground_paved(world,p):print("RACE GRID FAIL ",id," ",i," ",p)
	valid_races.sort()
	var markers:Dictionary={}
	for raw in game.authored_map_markers.markers:
		markers[str(raw.id)]=raw
	if not check("real_authored_contact_present",markers.has(CONTACT)):quit(1);return
	var contact:Dictionary=markers[CONTACT]
	check("career_uses_real_market_dispatch_contact",contracts.career_contact().get("id","")==CONTACT)
	var dashboard:Control=game.pause_menu.dashboard
	if check("actual_career_dashboard_available",is_instance_valid(dashboard)):
		game.pause_menu.pause_game()
		await process_frame
		dashboard.show_section("career")
		var fixer:Button=dashboard.content.get_node_or_null("FindFixer")
		if check("crown_career_fixers_button_enabled",is_instance_valid(fixer) and not fixer.disabled):
			fixer.pressed.emit()
			var map_hud:Node=get_first_node_in_group("streetbound_world_map_hud")
			var waypoint:Node=map_hud.waypoints
			check("career_actual_GPS_routes_to_authored_market_dispatch",waypoint.active and waypoint.destination_m.distance_to(point(contact))<.01 and waypoint.destination_name==contact.name)
			waypoint.clear_destination()
		game.pause_menu.resume_game()

	wallet.underground_reputation=1000
	wallet.player_xp=10000000
	# Use a real high capacity catalog vehicle, not an invented capacity.
	var truck:Dictionary=Catalog.find_by_id("ford-f150")
	wallet.owned[str(truck.id)]=true
	wallet.active_id=str(truck.id)
	if not check("actual_catalog_truck_for_high_tier_targets",Catalog.select(car,truck)):quit(1);return
	var valid_keys:Array[String]=[]
	var living:Node=game.get("living_world")
	if is_instance_valid(living):
		living.set("persist",false)
		living.set_process(false)
	var seen_positions:Dictionary={}
	for offer in contact.properties.offers:
		if str(offer.get("kind",""))!="robbery":continue
		# Test a legitimate open in-game rotation for every tier. This is
		# isolated fixture clock selection, not a bypass of ordinary locks.
		if is_instance_valid(living):
			for slot in 3:
				var seconds:=slot*Rules.ROTATION_SLOT_SECONDS+10
				if bool(Rules.rotation_state(offer,seconds).available):
					living.set("seconds",float(seconds)*LivingRules.RATE)
					break
		for site_id in Rules.robbery_target_ids(offer):
			var site:Dictionary=markers.get(site_id,{})
			var drop:Dictionary=markers.get(str(offer.destination_marker_id),{})
			var key:=Director.robbery_key(CONTACT,str(offer.id),site_id)
			if site.is_empty() or drop.is_empty():
				print("SITE QUALIFICATION ",key," verified=false missing marker")
				continue
			var clear:=true
			for marker in [contact,site,drop]:
				if not seen_positions.has(str(marker.id)):
					Grid.teleport(car,Grid.pose(point(marker),Vector2.RIGHT))
					world.stream_at(car.global_position)
					await frames(20)
					var collision:=car.test_move(car.global_transform,Vector2.ZERO,null,.06,true)
					seen_positions[str(marker.id)]=not collision
					print("MARKER CLEAR ",marker.id," ",not collision)
				clear=clear and bool(seen_positions[str(marker.id)])
			Grid.teleport(car,Grid.pose(point(contact),Vector2.RIGHT))
			world.stream_at(car.global_position);await frames(12)
			var prepared:Dictionary=contracts._prepare_offer(contact,offer,"standard",false,"")
			var plan:Dictionary={}
			if prepared.get("result","")=="ready":
				prepared.source.properties.erase("robbery_marker_ids")
				prepared.source.properties["robbery_marker_id"]=site_id
				plan=contracts._plan_start(prepared.source,prepared.offer,prepared.crew,false)
			var valid:bool=clear and plan.get("result","")=="ready" and str(plan.get("robbery",{}).get("id",""))==site_id
			print("SITE QUALIFICATION ",key," verified=",valid," prepared=",prepared.get("result","")," route=",plan.get("result","")," reason=",plan.get("message",prepared.get("message",""))," marker_clear=",clear)
			if valid:valid_keys.append(key)
	valid_keys.sort()
	print("QUALIFIED_RACES ",JSON.stringify(valid_races))
	print("QUALIFIED_ROBBERIES ",JSON.stringify(valid_keys))
	if "--qualify" in OS.get_cmdline_user_args():
		check("not_enabled_before_policy",not events.enabled)
	else:
		var policy:=Bonus.policy(Bonus.CROWN_WORLD_ID)
		check("configured_world_enabled",events.enabled and not policy.is_empty() and events.world_id==Bonus.CROWN_WORLD_ID)
		var expected_races:Array=policy.get("race_ids",[])
		var expected_robberies:Array=policy.get("robbery_target_keys",[])
		check("all_configured_races_are_verified_native_routes",not expected_races.is_empty() and expected_races.all(func(id):return id in valid_races))
		check("all_configured_exact_sites_are_verified_native_routes",not expected_robberies.is_empty() and expected_robberies.all(func(id):return id in valid_keys))
		check("director_contains_only_exact_configured_targets",events._race_keys.size()==expected_races.size() and events._robbery_keys.size()==expected_robberies.size())
		check("only_configured_crown_race_receipts",expected_races.all(func(id):return Bonus.valid_race_receipt(Bonus.CROWN_WORLD_ID,id)) and not Bonus.valid_race_receipt(Bonus.CROWN_WORLD_ID,"race-forged"))
		if not expected_robberies.is_empty():
			var fields:PackedStringArray=str(expected_robberies[0]).split("/")
			var reward_key:=Bonus.CROWN_WORLD_ID+"::"+fields[0]+"_"+fields[1]
			var selected:Dictionary={}
			for offer in contact.properties.offers:
				if str(offer.id)==fields[1]:selected=Rules.with_robbery_target(offer,fields[2]);break
			check("only_exact_crown_site_receipts",Bonus.valid_robbery_receipt(reward_key,selected) and not Bonus.valid_robbery_receipt(reward_key,selected.merged({"robbery_marker_id":"marker-forged"},true)))
			var before_balance:=wallet.balance
			check("crown_receipt_api_rejects_unconfigured_event_and_spoofed_site",wallet.record_multiplayer_race("a".repeat(48),1,1,20000,"street",wallet.active_id,{"id":"race-forged"},0,Bonus.CROWN_WORLD_ID,false,true).get("result")=="invalid_dynamic" and wallet.record_driving_contract("crown-forged-site-receipt",reward_key,"robbery",selected.merged({"robbery_marker_id":"marker-forged"},true),[],1,1.0,true).get("result")=="invalid_dynamic" and wallet.balance==before_balance)

		var clock:Array[int]=[7000000*360000+1000,1000]
		check("test_clock",events.set_test_clock(func():return clock))
		var snapshot:Dictionary=events.snapshot()
		check("crown_namespace",not snapshot.is_empty() and str(snapshot.id).begins_with("crown-dynamic:") and events.valid_token(snapshot.id,snapshot.kind,snapshot.target_id))
		var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
		if check("real_crown_hud_present",is_instance_valid(hud)):
			hud._poll_dynamic_event()
			check("actual_crown_live_HUD_and_minimap_show_canonical_bonus",not hud.dynamic_event.is_empty() and hud.dynamic_event.id==snapshot.id and hud.mini_view.activity_overlay.dynamic_event.id==snapshot.id and hud._dynamic_notice.visible and "HEAT" in hud._dynamic_title.text and "+50%" in hud._dynamic_bonus.text)

		var forged:Dictionary=snapshot.duplicate(true)
		forged.id=str(snapshot.id).replace("crown-dynamic:","haven-dynamic:")
		check("foreign_world_token_rejected_by_director_and_UI",not events.valid_token(forged.id,forged.kind,forged.target_id) and not events.claim(forged.id,forged.kind,forged.target_id) and View.normalized(forged,Bonus.CROWN_WORLD_ID,Vector2(world.data.size[0],world.data.size[1])).is_empty())
		check("qualified_preview_has_no_claim_or_cooldown",wallet.dynamic_event_claims.is_empty() and wallet.robbery_cooldowns.is_empty() and contracts.active.is_empty())
	print("CROWN DYNAMIC CATALOG: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
