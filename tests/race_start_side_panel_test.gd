extends SceneTree
## The compact on-location race card exposes the real event and goes through
## the existing gated start method; it never starts from outside the marker.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(name: String, okay: bool) -> void:
	print("%s %s" % ["PASS" if okay else "FAIL", name])
	if not okay:
		failures.append(name)

func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	var car: VehicleController2D = game.vehicle
	car.set_physics_process(false)
	var drag: Node = game.extra_races[0]
	drag.set_physics_process(false)
	var hud: Control = drag.get("status_strip")
	var card: PanelContainer = hud.get("start_panel")
	check("race_entry_card_is_under_half_concept_width",
		card.size.x <= 340.0 and card.size.y >= 320 and
		card.position.x > card.get_viewport_rect().size.x * .55)
	check("event_name_type_and_real_authored_distance",str(card.get("name_label").text)==str(drag.race_title) and str(card.get("kind_label").text).contains("POINT TO POINT") and is_equal_approx(float(card.get("data").distance_m),float(drag.navigation.length_m)))
	card.call("_refresh_course",true)
	var art: Control = card.get("route_preview")
	var route: PackedVector2Array = art.get("route_m")
	check("hero_graphic_uses_true_staging_and_finish",
		route.size()>=2 and route==drag.preview_course() and art.get("checkpoints_m")==drag.checkpoints)
	car.global_position = drag.start_m * 20.0
	car.rotation = drag.heading.angle() + PI / 2.0
	car.linear_velocity = Vector2.RIGHT * 7.0
	drag._refresh()
	check("above_15_mph_does_not_open_start_card",
		not card.visible and not drag.can_stage())
	car.linear_velocity = Vector2.RIGHT * 6.7056
	car.velocity = car.linear_velocity * 20.0
	drag._refresh()
	var button: Button = card.get("start_button")
	check("rolling_at_15_mph_opens_card_and_enables_start",
		card.visible and not button.disabled and
		button.text.contains("F") and button.text.contains("R3") and not hud.get("panel").visible)
	check("visible_race_entry_uses_real_world_map_model",art.get("model")!=null and art.get("model").get("data")==game.ground.data)
	var wallet:VehicleOwnership=game.vehicle_ownership
	wallet.persist_enabled=false
	var original_records:Dictionary=wallet.workshop.records.duplicate(true)
	var event_key:=str(drag.world_id)+"::"+str(drag.definition.id)
	wallet.workshop.records.erase(event_key)
	wallet.workshop.records["another-map::"+str(drag.definition.id)]=1234
	card.call("update_eligibility")
	check("unknown_authored_best_is_not_borrowed_from_other_map",not card.best_label.text.contains("1.23"))
	wallet.workshop.records[event_key]=48321
	card.call("update_eligibility")
	check("authored_race_card_reads_its_saved_event_best",card.best_label.text=="BEST  48.32s")
	wallet.workshop.records[event_key]=47258
	card.call("update_eligibility")
	check("authored_race_card_refreshes_new_personal_best",card.best_label.text=="BEST  47.26s")
	wallet.workshop.records=original_records
	var controls:Node=root.get_node("Controls")
	var old_key:InputEvent=controls.binding("interact","keyboard")
	var old_controller:InputEvent=controls.binding("interact","controller")
	# Exercise the same non-persistent setter and cache invalidation as
	# production bindings instead of bypassing the Controls service.
	controls.bind_key("interact",KEY_T,false)
	controls._replace_kind("interact","controller",null)
	card.call("update_eligibility")
	check("race_start_card_uses_current_remapped_input",button.text.contains("[T]") and not button.text.contains("R3") and card.hint_label.text.contains("T START"))
	controls._replace_kind("interact","keyboard",null)
	card.call("update_eligibility")
	check("unbound_race_interact_has_click_only_hint",not button.text.contains("[") and card.hint_label.text.contains("CLICK START"))
	controls._replace_kind("interact","keyboard",old_key)
	controls._replace_kind("interact","controller",old_controller)
	card.call("update_eligibility")
	button.pressed.emit()
	check("click_starts_same_race_as_F_with_zero_rolling_headstart",
		drag.state == "countdown" and car.linear_velocity.is_zero_approx() and
		car.velocity.is_zero_approx() and not card.visible and
		hud.get("panel").visible)
	drag.quit_race()
	hud.call("dismiss")
	drag._refresh()
	check("dismiss_preserves_race_state_and_shows_restore_chip",
		drag.state == "idle" and not card.visible and hud.get("restore_button").visible)
	hud.call("restore")
	check("restore_returns_to_start_event_card",
		card.visible and not hud.get("panel").visible)
	# Other race categories must expose actual distances and modes, not
	# illustrative entry fees or fictional prize values.
	for race in [game.extra_races[1],game.extra_races[2]]:
		var other_hud: Control = race.get("status_strip")
		var other_card: PanelContainer = other_hud.get("start_panel")
		other_card.call("_refresh_course",true)
		check(str(race.race_title) + "_real_route_and_reward",
			str(other_card.get("distance_label").text).ends_with(" MI") and
			str(other_card.get("rewards_label").text).contains("STREET REP") and
			other_card.get("route_preview").get("route_m").size() >= 2)
	print("RACE START SIDE PANEL: ", "PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
