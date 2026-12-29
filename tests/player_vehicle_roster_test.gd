extends SceneTree
## End-to-end vehicle roster and selector integration. Verify asset presence,
## fitted colliders, wheel positions, per-car dynamics and immediate selection.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Lights=preload("res://scripts/visual/vehicle_lights.gd")
const Traffic=preload("res://scripts/world/traffic_car.gd")
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(title: String, valid: bool, details: Variant = "") -> void:
	print("%s %s %s" % ["PASS" if valid else "FAIL", title, details])
	if not valid:
		failures.append(title)

func inspect_lamps(body:Node2D,sources:Dictionary,checked:Dictionary,errors:Array)->void:
	var sprite:=Lights.sprite_for(body)
	if not is_instance_valid(sprite) or sprite.texture==null:errors.append(["missing sprite"]);return
	var path:=sprite.texture.resource_path
	var source:Dictionary=sources.get(path,{})
	if source.is_empty():errors.append([path,"missing source metadata"]);return
	var layout:=Lights.fitted_layout(body)
	if not bool(layout.get("source_calibrated",false)) or not bool(layout.get("front_calibrated",false)) or not bool(layout.get("rear_calibrated",false)):
		errors.append([path,"source mapping rejected",layout]);return
	var image:=sprite.texture.get_image()
	if image==null:errors.append([path,"source pixels unavailable"]);return
	# Git text SVGs may have CRLF in Windows checkouts; preserve exact
	# source-content verification while canonicalizing text line endings only.
	var fingerprint:=FileAccess.get_sha256(path)
	if path.get_extension().to_lower()=="svg":
		fingerprint=FileAccess.get_file_as_string(path).replace("\r\n","\n").sha256_text()
	if fingerprint!=str(source.sha256):errors.append([path,"stale source fingerprint"])
	for kind in ["front","rear","reverse"]:
		var raw:Array=source.get(kind,[])
		var lenses:Array=layout.get(kind,[])
		if raw.size()!=lenses.size():errors.append([path,kind,"lens count"]);continue
		for i in raw.size():
			var row:Array=raw[i]
			var uv:=Vector2(float(row[0]),float(row[1]))
			var point:=Lights.source_point(sprite,uv)
			if not point.is_finite() or point.distance_to(lenses[i].point)>.001:errors.append([path,kind,"source pose mismatch"])
			var center:=Vector2i(uv*Vector2(image.get_size()));var radius:=Vector2i(maxi(2,ceili(image.get_width()/128.0)),maxi(2,ceili(image.get_height()/256.0)))
			var opaque:=false;var evidence:=false
			for y in range(maxi(0,center.y-radius.y),mini(image.get_height(),center.y+radius.y+1)):
				for x in range(maxi(0,center.x-radius.x),mini(image.get_width(),center.x+radius.x+1)):
					var c:=image.get_pixel(x,y)
					if c.a<.6:continue
					opaque=true
					if kind=="rear":
						evidence=evidence or (c.r>.22 and c.r-maxf(c.g,c.b)>.10)
					else:
						evidence=evidence or (c.get_luminance()>.44 and maxf(c.r,maxf(c.g,c.b))-minf(c.r,minf(c.g,c.b))<.36)
			if not opaque or (bool(row[4]) and not evidence):errors.append([path,kind,i,"source pixel evidence",row,opaque,evidence])
	checked[path]=true



func run() -> void:
	var vehicles: Array[Dictionary] = Catalog.all()
	check("all_259_playable_vehicle_assets_cataloged", vehicles.size() == 259, vehicles.size())
	var ids := {}
	var brands := {}
	var all_resources := true
	var all_metrics := true
	var unverified := 0
	for entry in vehicles:
		var id := str(entry.id)
		ids[id] = true
		brands[str(entry.brand)] = true
		all_resources = all_resources and ResourceLoader.exists(str(entry.texture))
		all_metrics = all_metrics and float(entry.length_m) > 3.0 and \
			float(entry.width_m) > 1.6 and float(entry.wheelbase_m) > 2.0 and \
			float(entry.mass_kg) > 450.0 and float(entry.brake_force_n) > 9000.0 \
			and float(entry.power_kw) > 70.0
		var capacity := Catalog.mission_capacity(entry)
		all_metrics = all_metrics and capacity.x>=1 and capacity.x<=9 and capacity.y>=0 and capacity.y<=2000
		if bool(entry.source_model_unverified):
			unverified += 1
	check("all_vehicle_pictures_exist", all_resources)
	check("unique_vehicle_ids", ids.size() == vehicles.size())
	check("twelve_vehicle_brands", brands.size() >= 12, brands.size())
	check("plausible_vehicle_baseline_data", all_metrics)
	check("unknown_images_remain_flagged", unverified >= 0 and unverified < vehicles.size(), unverified)
	check("truck_has_more_cargo_than_hypercar",Catalog.mission_capacity(Catalog.find_by_id("ford-f150")).y>Catalog.mission_capacity(Catalog.find_by_id("bugatti-chiron")).y)
	check("single_seater_and_three_seat_exceptions",Catalog.mission_capacity(Catalog.find_by_id("bac-mono"))==Vector2i(1,0) and Catalog.mission_capacity(Catalog.find_by_id("mclaren-f1")).x==3)
	check("escalade_capacity_propagates_to_config",Catalog.make_configuration(Catalog.find_by_id("cadillac-escalade")).seating_capacity==7)
	# Calibration fields must reject malformed values, and individual
	# axle hubs stay independent from neighboring car selections.
	var default_front := Vector2(0.075, 0.25)
	check("wheel_calibration_defaults_to_measured_wheelbase",
		Catalog._wheel_uv({}, "front_left_uv", default_front) == default_front)
	check("model_specific_front_hub_can_be_calibrated",
		Catalog._wheel_uv({"front_left_uv": [0.11, 0.19]},
			"front_left_uv", default_front) == Vector2(0.11, 0.19))
	check("invalid_hub_outside_body_is_ignored",
		Catalog._wheel_uv({"front_left_uv": [-0.2, 1.3]},
			"front_left_uv", default_front) == default_front)
	check("incomplete_hub_override_is_ignored",
		Catalog._wheel_uv({"front_left_uv": [0.12]},
			"front_left_uv", default_front) == default_front)
	var save_path := "user://streetbound_selected_vehicle.cfg"
	var old_save := FileAccess.get_file_as_string(save_path) if FileAccess.file_exists(save_path) else ""
	var main: Node = load("res://scenes/proving_ground.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.vehicle.set_physics_process(false)
	var selector: CanvasLayer = main.get_node_or_null("VehicleSelector")
	check("selector_attached_to_playable_scene", selector != null)
	if selector == null:
		quit(1)
		return
	check("no_garage_cards_at_game_start",
		selector.cards.is_empty() and selector.scroll is ScrollContainer and
		selector.grid is GridContainer)
	selector.open_menu()
	check("proving_ground_can_browse_every_car_after_open",
		selector.cards.size() == vehicles.size())
	check("vehicle_menu_pauses_driving",
		selector.overlay.visible and paused and not selector.launch_button.visible)
	selector.close_menu()
	check("vehicle_menu_restores_driving",
		not selector.overlay.visible and not paused and selector.launch_button.visible)
	selector._apply_filter("Ferrari")
	var visible_ferrari := 0
	for card in selector.cards:
		if (card.button as Button).visible:
			visible_ferrari += 1
	check("vehicle_search_filters_grid", visible_ferrari == 12, visible_ferrari)
	selector._apply_filter("")
	var player: VehicleController2D = main.vehicle
	var first_location := player.global_transform
	var per_brand_pass := true
	var brand_errors: Array[String] = []
	for brand in brands.keys():
		var entry := {}
		for item in vehicles:
			if str(item.brand) == str(brand):
				entry = item
				break
		if not Catalog.select(player, entry):
			per_brand_pass = false
			continue
		var shape := (player.get_node("CollisionShape2D") as CollisionShape2D).shape as CapsuleShape2D
		var wheels := player.get_node("Art/Wheels")
		var sprite := player.get_node("Art/Sprite") as Sprite2D
		var bounds: Rect2 = wheels.visible_bounds
		var display_size := Catalog.display_size_px(entry)
		var expected_width: float = display_size.x
		var expected_length: float = display_size.y
		var good := absf(bounds.size.x - expected_width) < expected_width * 0.16 and \
			absf(bounds.size.y - expected_length) < expected_length * 0.16 and \
			shape.radius > 8.0 and shape.height > shape.radius * 2.0 and \
			sprite.texture != null and \
			is_equal_approx(player.config.mass_kg, float(entry.mass_kg)) and \
			is_equal_approx(player.config.engine_power_kw, float(entry.power_kw)) \
			and player.global_position.distance_to(first_location.origin) < 0.01
		if not good:
			brand_errors.append("%s: actual=%s desired=(%.1f,%.1f) collider=%s" % [
				str(brand), bounds.size, expected_width, expected_length,
				[shape.radius, shape.height]])
		per_brand_pass = per_brand_pass and good
	check("all_brands_instantiate_with_fitted_art_and_physics", per_brand_pass, brand_errors)
	# Every binary should be selectable, not just one representative brand.
	var missing_models: Array[String] = []
	var lamp_errors:Array=[];var lamp_checked:Dictionary={}
	var lamp_sources:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Lights.LAYOUT_PATH)).sources
	for entry in vehicles:
		if not Catalog.select(player, entry):
			missing_models.append(str(entry.display_name))
			continue
		var sprite := player.get_node("Art/Sprite") as Sprite2D
		var shape := (player.get_node("CollisionShape2D") as CollisionShape2D).shape as CapsuleShape2D
		var wheels := player.get_node("Art/Wheels")
		var size: Vector2 = wheels.visible_bounds.size
		if sprite.texture == null or shape == null or size.x < 25.0 or size.y < 50.0:
			missing_models.append(str(entry.display_name))
		inspect_lamps(player,lamp_sources,lamp_checked,lamp_errors)
	check("every_catalog_vehicle_can_be_equipped", missing_models.is_empty(), missing_models)
	check("all_259_actual_playable_sprite_lamps_are_mapped_to_current_source_pixels",lamp_checked.size()==vehicles.size() and lamp_errors.is_empty(),[lamp_checked.size(),lamp_errors.slice(0,24)])
	# Civilian slot overrides and all police artwork use the real moving
	# Sprite2D region/crop, not player bounds or invented model-specific offsets.
	var traffic_errors:Array=[];var traffic_checked:Dictionary={}
	for slot in Traffic.model_count():
		var actor:=Traffic.new()
		actor.model_index=slot;root.add_child(actor);actor.set_physics_process(false)
		inspect_lamps(actor,lamp_sources,traffic_checked,traffic_errors)
		actor.free()
	var police:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/police_vehicle_catalog.json"))
	for model in police.vehicles:
		var actor:=Traffic.new();actor.patrol_model=model;root.add_child(actor);actor.set_physics_process(false)
		inspect_lamps(actor,lamp_sources,traffic_checked,traffic_errors)
		actor.free()
	check("all_actual_traffic_and_police_lamp_sources_match_display_region",traffic_checked.size()==Traffic.model_count()+police.vehicles.size() and traffic_errors.is_empty(),[traffic_checked.size(),traffic_errors.slice(0,24)])
	var slow := Catalog.find_by_id("ford-fiesta")
	var fast := Catalog.find_by_id("bugatti-chiron")
	check("distinct_power_to_weight_ratios",
		float(fast.power_kw) / float(fast.mass_kg) > \
		float(slow.power_kw) / float(slow.mass_kg) * 2.0)
	check("distinct_braking_capacity",
		float(fast.brake_force_n) > float(slow.brake_force_n))
	selector.open_menu()
	selector._choose(slow)
	check("clicking_car_equips_and_resumes",
		not paused and not selector.overlay.visible and \
		is_equal_approx(player.config.mass_kg, float(slow.mass_kg)))
	var saved := ConfigFile.new()
	check("selected_vehicle_id_persists",
		saved.load("user://streetbound_selected_vehicle.cfg") == OK and \
		str(saved.get_value("vehicle", "selected_id", "")) == str(slow.id))
	var pause_dash: Control = main.pause_menu.dashboard
	pause_dash._refresh_car()
	check("pause_dashboard_shows_selected_vehicle",
		pause_dash.car_name.text == str(slow.display_name))
	if old_save.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	else:
		var file := FileAccess.open(save_path, FileAccess.WRITE)
		if file != null:
			file.store_string(old_save)
	print("PLAYER VEHICLE ROSTER: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
