extends SceneTree
## Confirm supplied traffic art, collision bodies, impact response, and lane
## return from actual displacement. No wall-clock or rendered screenshot needed.
const CarScript = preload("res://scripts/world/traffic_car.gd")
const Network = preload("res://scripts/world/traffic_network.gd")
const Flow = preload("res://scripts/world/traffic_flow.gd")
const PlayerScene = preload("res://scenes/vehicle.tscn")
const Police = preload("res://scripts/world/police_pursuit.gd")

class PatrolTestWorld:
	extends Node2D
	var data: Dictionary={}
	func surface_at(_position: Vector2) -> Dictionary:
		return {"name":"ASPHALT","grip":1.0,"rolling":1.0}
const PPM := 20.0
var failures: Array[String] = []
var police_contacts := 0


func _initialize() -> void:
	call_deferred("run")


func check(label: String, valid: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if valid else "FAIL",label,detail])
	if not valid:
		failures.append(label)


func check_commercial_crop_variants() -> void:
	var variants:={8:[Vector2i(240,508),Vector2i(244,508)],9:[Vector2i(228,504),Vector2i(232,504)]}
	var replacement_paths:={8:"res://assets/traffic-original/pickup.svg",9:"res://assets/traffic-original/box_truck.svg"}
	for slot: int in [8,9]:
		var source_path: String=CarScript.MODEL_PATHS[slot]
		var saved_rect: Rect2i=CarScript.crop_cache[source_path]
		for variant: Vector2i in variants[slot]:
			CarScript.crop_cache[source_path]=Rect2i(saved_rect.position,variant)
			CarScript.art_cache.erase(slot)
			var car:=CharacterBody2D.new()
			car.set_script(CarScript)
			car.set("model_index",slot)
			car.position=Vector2(2000,2000)
			root.add_child(car)
			await physics_frame
			var art: Dictionary=CarScript.appearance_for(slot)
			var sprite:=car.get_node_or_null("VehicleArtwork") as Sprite2D
			var collider:=car.get_node_or_null("VehicleCollider") as CollisionShape2D
			var original:=Vector2(variant)
			var expected:=original*minf(41.8/original.x,83.6/original.y)*Vector2(1.32,1.20)
			var label: String="%02d_%dx%d"%[slot,variant.x,variant.y]
			check("commercial_import_art_"+label,not art.is_empty() and art.texture.resource_path==replacement_paths[slot] and art.source_aspect==original and art.aspect==original)
			check("commercial_import_fit_"+label,sprite!=null and (sprite.region_rect.size*sprite.scale).is_equal_approx(expected) and Vector2(car.get("width_px"),car.get("length_px")).is_equal_approx(expected))
			var shape:=collider.shape as CapsuleShape2D
			var expected_radius:=clampf(expected.x*.44,8.0,expected.x*.45)
			check("commercial_import_collision_"+label,shape!=null and is_equal_approx(shape.radius,expected_radius) and is_equal_approx(shape.height,maxf(expected_radius*2.1,expected.y*.95)))
			var parked: Dictionary=preload("res://scripts/world/coast_scenery.gd").parked_art_for(slot)
			check("commercial_import_parked_"+label,parked.texture==art.texture and parked.source_aspect==original and parked.region==art.region)
			car.queue_free()
			await physics_frame
		# Incompatible proportions remain on original art rather than
		# stretching a replacement to an unrelated body.
		CarScript.crop_cache[source_path]=Rect2i(saved_rect.position,Vector2i(160,saved_rect.size.y))
		CarScript.art_cache.erase(slot)
		check("commercial_wrong_aspect_fallback_%02d"%slot,CarScript.appearance_for(slot).texture.resource_path==source_path)
		CarScript.crop_cache[source_path]=saved_rect
		CarScript.art_cache.erase(slot)


func run() -> void:
	check("all_supplied_traffic_models_registered",CarScript.model_count() == 10,CarScript.model_count())
	var expected_paths := [
		"res://assets/Vehicles/Traffic Vehicles/Electric Traffic.png",
		"res://assets/Vehicles/Traffic Vehicles/Car1.png",
		"res://assets/Vehicles/Traffic Vehicles/Sedan.png",
		"res://assets/Vehicles/Traffic Vehicles/SportSUV.png",
		"res://assets/Vehicles/Traffic Vehicles/SUV.png",
		"res://assets/Vehicles/Traffic Vehicles/Minivan.png",
		"res://assets/Vehicles/Traffic Vehicles/Van.png",
		"res://assets/Vehicles/Traffic Vehicles/Taxi.png",
		"res://assets/Vehicles/Traffic Vehicles/Pickup Truck.png",
		"res://assets/Vehicles/Traffic Vehicles/Box Truck.png"
	]
	check("renamed_traffic_paths_preserve_slots",CarScript.MODEL_PATHS == expected_paths,
		CarScript.MODEL_PATHS)
	for path in expected_paths:
		check("current_texture_imported", ResourceLoader.exists(path, "Texture2D"), path)
	for i in CarScript.model_count():
		var car := CharacterBody2D.new()
		car.set_script(CarScript)
		car.set("model_index", i)
		car.position = Vector2(250 + i * 115, 950)
		root.add_child(car)
		await physics_frame
		var sprite: Sprite2D = car.get_node_or_null("VehicleArtwork")
		check("model_%02d_png_loaded" % i,sprite != null,
			CarScript.MODEL_PATHS[i])
		if sprite != null:
			var key:="traffic-%02d" % i
			var expected_texture:String=expected_paths[i]
			if preload("res://scripts/visual/skyline_assets.gd").active(key):
				expected_texture="res://assets/Skyline/"+key+".webp"
			elif i in [6,8,9]:
				expected_texture={6:"res://assets/traffic-original/van.svg",8:"res://assets/traffic-original/pickup.svg",9:"res://assets/traffic-original/box_truck.svg"}[i]
			check("model_%02d_uses_current_texture" % i,
				sprite.texture.resource_path == expected_texture, sprite.texture.resource_path)
			var image: Image = sprite.texture.get_image()
			var corner: Color = image.get_pixel(0,0)
			var middle: Color = image.get_pixel(image.get_width()/2,image.get_height()/2)
			print("TRAFFIC MODEL %d alpha corner=%.3f center=%.3f" % [
				i,corner.a,middle.a])
			check("model_%02d_visible_bounds" % i,
				sprite.region_rect.size.x > 4 and sprite.region_rect.size.y > 4,
				sprite.region_rect)
			var fitted := sprite.region_rect.size * sprite.scale
			if absf(sin(sprite.rotation))>.5:fitted=Vector2(fitted.y,fitted.x)
			var art: Dictionary=CarScript.appearance_for(i)
			var aspect: Vector2=art.aspect
			var original:=aspect*minf(41.8/aspect.x,83.6/aspect.y)
			check("model_%02d_original_proportions_scaled" % i,fitted.is_equal_approx(original*Vector2(1.32,1.20)) and fitted.is_equal_approx(Vector2(float(car.get("width_px")),float(car.get("length_px")))),fitted)
		var collider: CollisionShape2D = car.get_node_or_null("VehicleCollider")
		check("model_%02d_has_live_collision" % i,
			car.collision_layer == 1 and car.collision_mask == 3 and
			collider != null and not collider.disabled and
			car.is_in_group("traffic_vehicle") and not collider.visible)
		car.queue_free()
		await physics_frame

	# Deterministic cross-version reproduction of the observed imported
	# alpha bounds. These variants must select the same refined artwork
	# and still preserve the original geometry exactly. Test the actual
	# moving sprite and collider as well as the shared parked draw cache.
	if not preload("res://scripts/visual/skyline_assets.gd").preview_enabled():
		await check_commercial_crop_variants()

	# Patrols are a moving-traffic role, not a pursuit or a parked-car slot.
	var patrols: Array[Dictionary] = CarScript.patrol_models()
	var expected_patrols := ["police-crown-vic", "police-explorer", "police-f150",
		"police-charger", "police-challenger"]
	var patrol_ids: Array = []
	for model in patrols:
		patrol_ids.append(model["id"])
		var patrol := CharacterBody2D.new()
		patrol.set_script(CarScript)
		patrol.set("patrol_model", model)
		patrol.position = Vector2(8000, 18000)
		root.add_child(patrol)
		await physics_frame
		var sprite := patrol.get_node_or_null("VehicleArtwork") as Sprite2D
		var collider := patrol.get_node_or_null("VehicleCollider") as CollisionShape2D
		check("patrol_art_%s" % model["id"], sprite != null and
			sprite.texture.resource_path == str(model["texture"]) and
			is_equal_approx(sprite.rotation_degrees, float(model["sprite_rotation_degrees"])))
		check("patrol_role_%s" % model["id"], patrol.is_in_group("traffic_vehicle") and
			patrol.is_in_group("police_patrol") and not patrol.is_in_group("police_vehicle") and
			collider != null and not collider.disabled and
			is_equal_approx(float(patrol.get("length_px")), preload("res://scripts/vehicle/player_vehicle_catalog.gd").display_size_px(model).y))
		var origin := patrol.position
		patrol.call("move_traffic", Vector2.UP * 12.0, 0.1)
		check("patrol_physical_movement_%s" % model["id"], patrol.position.distance_to(origin) > 1.0)
		patrol.queue_free()
		await physics_frame
	check("only_five_patrol_models", patrol_ids == expected_patrols, patrol_ids)
	var spawn_ids: Array = []
	for serial in range(Flow.PATROL_INTERVAL * 5):
		var selection: Dictionary = Flow.patrol_for_spawn(serial, 0)
		if not selection.is_empty():
			spawn_ids.append(selection["id"])
		check("patrol_cap_%d" % serial, Flow.patrol_for_spawn(serial, Flow.MAX_AMBIENT_PATROLS).is_empty())
	check("patrol_rotation_and_frequency", spawn_ids == expected_patrols, spawn_ids)
	check("civilian_slots_unchanged", CarScript.model_count() == 10)
	# This car is deliberately pushed away from a legal lane.
	var flow: Node2D = Node2D.new()
	flow.set_script(preload("res://scripts/world/traffic_flow.gd"))
	flow.name = "TrafficFlowTest"
	var graph=Network.new()
	var source = {
		"roads":[{
			"name":"Long Town Road","start":"a","end":"b",
			"kind":"local","surface":"ASPHALT","width":10.0,"lanes":2,
			"points":[[50.0,200.0],[650.0,200.0]]
		}],
		"junctions":[]
	}
	graph.build(source)
	check("test_route_generated",graph.edges.size() >= 2,graph.edges.size())
	var lane: Dictionary = graph.edges[0]
	var initial: Dictionary = graph.point_on_edge(0,300.0*20.0)
	var actor := CharacterBody2D.new()
	actor.set_script(CarScript)
	if not patrols.is_empty():
		actor.set("patrol_model", patrols[0])
	actor.position=initial.position
	actor.rotation=float(initial.angle)
	root.add_child(actor)
	await physics_frame
	var player := PlayerScene.instantiate()
	player.position=actor.position+Vector2(0,1000)
	root.add_child(player)
	player.set_physics_process(false)
	await physics_frame
	flow.network=graph
	flow.player=player
	flow.active_junctions={}
	# Bypass _ready: it requires a full streamed Testing Map world.
	var agent: Dictionary = {
		"uid":1,"node":actor,"edge":0,"progress":6000.0,
		"speed":70.0,"cruise":160.0,"next":-2,
		"stop_wait":0.0,"stop_done":false,
		"recovery_time":0.0,"recovery_refresh":0.0,"recovery_goal":{}
	}
	actor.receive_impact(Vector2(0,400))
	check("impact_starts_recovery",actor.recovering and actor.impact_count==1)
	var before: Vector2 = actor.position
	for frame in 60:
		await physics_frame
		flow._recover_agent(agent,1.0/60.0)
	check("knockback_has_real_displacement",actor.position.distance_to(before)>3.0,
		actor.position.distance_to(before))
	var recovered := false
	for frame in 900:
		await physics_frame
		flow._recover_agent(agent,1.0/60.0)
		if not actor.recovering:
			recovered=true
			break
	check("crashed_car_finds_drivable_lane",recovered,
		[actor.position,agent.progress])
	check("recovered_car_on_directional_edge",int(agent.edge)>=0 and
		int(agent.edge)<graph.edges.size(),agent.edge)
	var target: Dictionary = graph.recovery_target(actor.position,Vector2.UP.rotated(actor.rotation),0)
	check("recovery_search_uses_real_road",not target.is_empty(),target.get("distance_px",INF))
	# Actual post-crash body coordinates take priority over stale route progress.
	# A player ahead must make both normal AI driving and recovery yield.
	actor.rotation = 0.0
	player.position = actor.position + Vector2.UP * PPM * 5.0
	check("player_ahead_stops_post_crash_traffic",
		flow._player_awareness(agent, PPM * 6.0) <= 0.01)
	player.position = actor.position + Vector2.DOWN * PPM * 5.0
	check("player_behind_does_not_stop_traffic",
		is_equal_approx(flow._player_awareness(agent, PPM * 6.0), PPM * 6.0))
	player.position = actor.position + Vector2.RIGHT * PPM * 5.0
	check("neighboring_lane_does_not_stop_traffic",
		is_equal_approx(flow._player_awareness(agent, PPM * 6.0), PPM * 6.0))
	var other=CharacterBody2D.new()
	other.set_script(CarScript)
	other.position=Vector2(9000,9000)
	root.add_child(other)
	await physics_frame
	var player2:=PlayerScene.instantiate()
	player2.position=Vector2(9000,9400)
	root.add_child(player2)
	player2.set_physics_process(false)
	player2.police_collision.connect(func(_speed: float): police_contacts += 1)
	await physics_frame
	# Test the exact same collision callback used by the player controller:
	# impact physically displaces the traffic car without disabling collision.
	player2.linear_velocity = Vector2.UP*18.0
	for frame in 100:
		await physics_frame
		player2.step_vehicle(1.0/60.0,Vector4.ZERO)
		if int(other.impact_count)>0:
			break
	check("player_car_collision_pushes_traffic",other.impact_count>0,other.impact_count)
	check("player_keeps_momentum_against_traffic",
		player2.linear_velocity.length() > 4.5,player2.linear_velocity)
	check("collision_keeps_player_velocity_synced",player2.velocity.distance_to(
		player2.linear_velocity*20.0)<0.02,player2.velocity)
	check("civilian_crash_does_not_report_police_contact", police_contacts == 0)
	# Repeat the real physics collision with a police patrol, not a synthetic signal.
	var police_car := CharacterBody2D.new()
	police_car.set_script(CarScript)
	if not patrols.is_empty():
		# A higher-tier roaming model must respond to its own crash at heat 1.
		police_car.set("patrol_model", patrols[-1])
	police_car.position = Vector2(15000,15000)
	root.add_child(police_car)
	player2.position = Vector2(15000,15400)
	player2.rotation = 0.0
	player2.linear_velocity = Vector2.UP*18.0
	var test_world:=PatrolTestWorld.new()
	test_world.data=source
	root.add_child(test_world)
	flow.agents.append({"node":police_car,"uid":77})
	flow.active_junctions[9]=77
	var pursuit:=Police.new()
	pursuit.player=player2
	pursuit.world=test_world
	pursuit.traffic=flow
	root.add_child(pursuit)
	await physics_frame
	for frame in 100:
		await physics_frame
		player2.step_vehicle(1.0/60.0,Vector4.ZERO)
		if police_contacts > 0:
			break
	check("real_police_patrol_crash_reports_contact", police_contacts > 0, police_contacts)
	# The collision signal is deferred so the traffic/body handoff is safe.
	await process_frame
	check("struck_patrol_starts_one_star_pursuit",pursuit.wanted_level==1 and pursuit.phase=="chase" and not pursuit.units.is_empty())
	check("struck_patrol_removed_from_ambient_recovery_and_junctions",flow.agents.is_empty() and flow.active_junctions.is_empty())
	if not pursuit.units.is_empty():
		var responder: VehicleController2D=pursuit.units[0].car
		check("actual_higher_tier_patrol_becomes_first_responder",str(pursuit.units[0].model_id)==str(patrols[-1].id) and responder.is_in_group("police_vehicle"))
		check("converted_patrol_has_siren_and_lights",responder.get_node_or_null("EmergencyEffects")!=null)
		check("converted_patrol_preserves_crash_location",responder.global_position.distance_to(Vector2(15000,15000))<100.0)
	else:
		check("actual_higher_tier_patrol_becomes_first_responder",false)
	if not pursuit.units.is_empty():
		# Drive the actual pursuit timeout across its boundary, with the
		# suspect outside all officers' sight and no intervening new contact.
		pursuit.set_physics_process(false)
		player2.global_position=Vector2(30000,30000)
		pursuit.phase="search"
		pursuit.search_clock=19.8
		pursuit._physics_process(0.1)
		check("one_star_search_does_not_expire_before_twenty_seconds",pursuit.wanted_level==1 and pursuit.phase=="search")
		pursuit._physics_process(0.2)
		check("one_star_search_expires_after_twenty_seconds",pursuit.wanted_level==0 and pursuit.phase=="clear")
	pursuit.queue_free()
	test_world.queue_free()
	flow.free()
	print("TRAFFIC ART / COLLISION / RECOVERY: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
