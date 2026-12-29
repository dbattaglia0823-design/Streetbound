extends SceneTree
## Regression for the three-column pause hub: actual event data, current car,
## saved driver stats, waypoint selection, dynamic Cars, and retained game flows.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL",label])
	if not ok:
		failures.append(label)

func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var pause = game.pause_menu
	var dash = pause.dashboard
	check("hi_res_pause_map_is_lazy_at_game_start", dash.detail_render == null)
	# The pause render must remain native even with compact driving tiles.
	var hud: Variant = get_first_node_in_group("streetbound_world_map_hud")
	hud.set_detailed_minimap(false)
	check("driving_minimap_uses_compact_tiles", hud.mini_view.ink.lightweight and hud.mini_view.ink.mirror == null)
	pause.pause_game()
	await process_frame
	check("pause_hub_replaces_visible_legacy_layout",
		paused and dash.visible and pause.pause_screen.visible and
		is_zero_approx(pause.pause_screen.modulate.a))
	check("navigation_contains_concept_sections",
		["resume","map","events","career","cars","upgrades","settings","main_menu","quit","more"].all(
			func(name: String) -> bool: return dash.nav_buttons.has(name)))
	check("pause_navigation_browses_cars_but_keeps_management_in_garage",dash.nav_buttons.cars.visible and dash.nav_buttons.cars.text=="CARS" and not dash.nav_buttons.has("collection") and not dash.nav_buttons.upgrades.visible and dash.nav_buttons.garage.visible)
	var quit_style := dash.nav_buttons["quit"].get_theme_stylebox("normal") as StyleBoxFlat
	check("exit_game_has_red_danger_style",quit_style!=null and quit_style.bg_color==Color("#b51e30"))
	check("events_selected_with_three_column_layout",
		dash.section=="events" and
		dash.get_node("Navigation").position.x < dash.content.position.x and
		dash.content.position.x < dash.get_node("DriverCard").position.x and
		dash.get_node("AreaMapCard").position.y > dash.get_node("CurrentCarCard").position.y)
	check("actual_driver_cash_and_xp",
		dash.driver_level.text.contains(str(game.vehicle_ownership.player_level())) and
		dash.driver_balance.text.contains(dash._money(int(game.vehicle_ownership.balance))) and
		is_equal_approx(float(dash.driver_xp.value),
			float(load("res://scripts/vehicle/race_progression.gd").player_level_progress(
				game.vehicle_ownership.player_xp))))
	dash.show_section("career")
	check("career_page_uses_saved_reputation", dash.section=="career" and dash.content.get_node("CareerRank/Reputation").text.contains(str(game.vehicle_ownership.underground_reputation)) and dash.content.has_node("Robbery_bank/State") and dash.content.has_node("FindFixer"))
	dash.show_section("events")
	check("current_car_uses_live_vehicle_stats",
		dash.car_name.text == str(load("res://scripts/vehicle/player_vehicle_catalog.gd").find_by_id(
			str(game.vehicle_ownership.active_id)).display_name) and
		dash.car_power.text == "%.0f HP" % (game.vehicle.config.engine_power_kw*1.341022) and
		dash.car_level.text.contains("CAR LV"))
	check("pause_map_uses_dedicated_high_resolution_world_render",
		dash.detail_render != null and dash.detail_view != null and
		dash.detail_render.size == Vector2i(960,880) and
		dash.detail_view.get_viewport() == dash.detail_render and
		dash.detail_view.ink.mirror_enabled and not dash.detail_view.ink.lightweight and
		dash.detail_view.ink.mirror != hud.mini_view.ink.mirror and
		dash.detail_render.render_target_update_mode == SubViewport.UPDATE_ALWAYS)
	# Verify actual native world chunks arrive in the independently rendered
	# pause viewport, rather than just accepting a renderer-mode flag.
	for i in 12:
		if not dash.detail_view.ink.mirror.chunks.is_empty():break
		await process_frame
	check("pause_map_streams_real_native_chunks",
		dash.detail_view.ink.mirror.built_count>0 and not dash.detail_view.ink.mirror.chunks.is_empty())
	check("full_atlas_remains_native_with_compact_driving_tiles",
		not hud.full_view.ink.lightweight and hud.full_view.ink.mirror != null and
		hud.full_view.ink.mirror != dash.detail_view.ink.mirror)
	check("pause_map_scales_geography_and_icons_consistently",
		is_equal_approx(
			dash.detail_view.pixels_per_m / hud.mini_view.pixels_per_m,
			960.0 / 244.0) and
		is_equal_approx(float(dash.detail_view.get_meta("pause_render_density", 1.0)), 2.0) and
		is_equal_approx(float(dash.detail_view.ink.label_scale), 2.0) and
		is_equal_approx(dash.detail_view.cursor.scale.x, 2.0))
	check("pause_map_race_guidance_matches_normal_atlas",
		dash.detail_view.race_overlay.get("navigation") == hud._active_race_navigation())
	check("map_previews_crop_without_stretching_low_resolution_minimap",
		dash.map_image.texture == dash.detail_render.get_texture() and
		dash.map_image.texture != hud.mini_render.get_texture() and
		dash.map_image.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED and
		dash.map_image.clip_contents)
	var driver_card: Control = dash.get_node("DriverCard")
	var car_card: Control = dash.get_node("CurrentCarCard")
	var area_card: Control = dash.get_node("AreaMapCard")
	check("right_hand_cards_have_nonoverlapping_vertical_bounds",
		driver_card.position.y + driver_card.size.y < car_card.position.y and
		car_card.position.y + car_card.size.y < area_card.position.y and
		area_card.position.y + area_card.size.y <= 747)
	var cash_caption: Control = driver_card.get_node("CashCaption")
	print("PAUSE BOUNDS driverXP=",dash.driver_xp.get_rect(),
		" cash=",dash.driver_balance.get_rect(),
		" cashLabel=",cash_caption.get_rect(),
		" district=",dash.driver_district.get_rect(),
		" mapTexture=",dash.map_image.get_rect(),
		" mapStatus=",dash.map_status.get_rect())
	check("driver_cash_xp_and_district_do_not_overlap",
		not dash.driver_xp.get_rect().intersects(dash.driver_balance.get_rect()) and
		not dash.driver_xp.get_rect().intersects(cash_caption.get_rect()) and
		not dash.driver_balance.get_rect().intersects(dash.driver_district.get_rect()) and
		dash.driver_district.position.y + dash.driver_district.size.y <= driver_card.size.y)
	check("cash_and_footer_have_readable_separate_backing",
		dash.get_node("FooterBacking") != null and
		(dash.get_node("FooterBacking") as Panel).size.x > 1300 and
		pause.background.color.a > 0.7)
	check("area_map_label_stays_below_image_and_inside_card",
		dash.map_status.position.y >= dash.map_image.position.y + dash.map_image.size.y and
		dash.map_status.position.y + dash.map_status.size.y < area_card.size.y)
	check("real_events_populate_cards",
		dash.event_rows.size() > 0 and dash.events_list.get_child_count()==dash.event_rows.size())
	var current_difficulty_labels:=true
	for i in dash.event_rows.size():
		var race:Node=dash._available_events()[i]
		if not dash._event_definition(race).is_empty():
			current_difficulty_labels=current_difficulty_labels and str(dash.event_rows[i].get_node("EventType").text).contains("CHOOSE DIFFICULTY")
	check("authored_events_show_selectable_not_fixed_difficulty",current_difficulty_labels)
	var maps_match:=true
	for i in dash.event_rows.size():
		var race: Node=dash._available_events()[i]
		var art: Control=dash.event_rows[i].get_node("ActualRaceRouteGraphic")
		var path: PackedVector2Array=art.get("route_m")
		maps_match=maps_match and art.get("model")==hud.model and path==dash._race_route(race) and path.size()>=2
		var navigation: RefCounted=race.get("navigation") as RefCounted
		maps_match=maps_match and bool(art.get("closed"))==(bool(navigation.get("closed")) if navigation!=null else false)
	check("event_cards_share_actual_world_geometry_and_race_routes",maps_match)
	var waypoint_race: Node = null
	for race in get_nodes_in_group("streetbound_race"):
		if bool(race.get("available")):
			waypoint_race=race
			break
	check("at_least_one_real_event_is_available",waypoint_race!=null)
	if waypoint_race!=null and dash.event_rows.size()>0:
		var selected_race=dash._available_events()[0]
		dash.event_rows[0].pressed.emit()
		var waypoint = hud.waypoints
		check("event_card_sets_real_driving_waypoint",
			waypoint.active and
			waypoint.destination_m.distance_to(selected_race.start_m)<.01 and
			waypoint.destination_name==str(selected_race.race_title) and
			dash.section=="map" and paused)
	var description: Label = dash.content.get_node("DestinationHelp")
	var preview: TextureRect = dash.content.get_node("InteractiveAreaPreview")
	check("map_page_crops_high_res_preview_without_distortion",
		preview.texture == dash.detail_render.get_texture() and
		preview.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED and
		preview.clip_contents and
		preview.get_rect().end.x < dash.content.size.x and
		preview.get_rect().end.y < dash.content.size.y)
	check("navigation_help_no_longer_overflows_into_car_panel",
		description.clip_text and
		description.get_rect().end.x < dash.content.size.x and
		description.get_rect().end.y < dash.content.size.y and
		description.text.contains("Resume"))
	# Use the real roster and placed dealerships, not a manually curated UI list.
	var catalog: Array[Dictionary] = load(
		"res://scripts/vehicle/player_vehicle_catalog.gd").all()
	dash.show_section("cars")
	check("car_browser_initial_allocation_is_bounded",
		dash.section=="cars" and dash.car_rows.size()==mini(18,catalog.size()) and
		dash.content.get_node_or_null("CarScroller")!=null and
		dash.content.get_node_or_null("CarsWorkInProgress")==null and
		dash.car_count_label.text=="%d / %d CARS" % [catalog.size(),catalog.size()])
	var ordered: Array[Dictionary] = dash._sorted_cars()
	var ascending := true
	for i in range(1,ordered.size()):
		if dash._car_price_less(ordered[i],ordered[i-1]):
			ascending=false
			break
	check("car_catalog_sorted_by_actual_price_low_to_high",ascending)
	var cached_sort_key:Array=dash._car_sort_keys[0]
	var reordered_copy:Array[Dictionary]=dash._sorted_cars()
	reordered_copy.reverse()
	check("unchanged_catalog_reuses_sort_and_returns_independent_array",
		is_same(cached_sort_key,dash._car_sort_keys[0]) and
		str(dash._sorted_cars()[0].id)==str(ordered[0].id))
	while dash.car_load_more.visible:
		dash._append_car_batch()
	check("all_catalog_cars_accessible_with_incremental_loading",
		dash.car_rows.size()==catalog.size() and not dash.car_load_more.visible)
	dash._filter_cars("this car does not exist")
	check("car_browser_search_filters_without_changing_catalog",
		dash.car_count_label.text=="0 / %d CARS" % catalog.size() and
		dash.car_rows.is_empty() and not dash.car_load_more.visible)
	dash._filter_cars("")
	check("car_browser_search_restores_all_vehicles",
		dash.car_count_label.text=="%d / %d CARS" % [catalog.size(),catalog.size()] and
		dash.car_rows.size()==mini(18,catalog.size()))
	# A newly added entry must appear without any pause-menu source edits.
	var new_car: Dictionary = catalog[0].duplicate()
	new_car["id"]="test-future-catalog-car"
	new_car["display_name"]="Future Catalog Car"
	new_car["price_usd"]=1
	catalog.append(new_car)
	dash.show_section("cars")
	check("new_catalog_car_appears_in_price_order_automatically",
		dash.car_rows.size()==mini(18,catalog.size()) and
		str(dash.car_rows[0].entry.id)=="test-future-catalog-car")
	new_car["dealership_id"]="missing-dealership"
	dash.show_section("cars")
	check("cars_with_no_valid_dealer_stay_visible_but_cannot_route",
		dash.car_rows.size()==mini(18,catalog.size()) and
		str(dash.car_rows[0].entry.id)=="test-future-catalog-car" and
		(dash.car_rows[0].row as Button).disabled)
	# Same-length mutations must not retain stale sort keys or outdated
	# record references, and a removed entry must disappear immediately.
	new_car["price_usd"]=9223372036854775807
	check("live_catalog_reprice_invalidates_cached_order",
		str(dash._sorted_cars().back().id)=="test-future-catalog-car")
	new_car["price_usd"]=1
	var replacement:Dictionary=new_car.duplicate()
	replacement["dealership_id"]="another-missing-dealership"
	var live_index:=catalog.find(new_car)
	catalog[live_index]=replacement
	dash._filter_cars("")
	check("same_sort_keys_replaced_record_retains_current_identity",
		not dash.car_rows.is_empty() and
		is_same(dash.car_rows[0].entry,replacement) and
		(dash.car_rows[0].row as Button).disabled)
	catalog.erase(replacement)
	var after_removal:Array[Dictionary]=dash._sorted_cars()
	check("live_catalog_removal_invalidates_cached_order",
		after_removal.size()==catalog.size() and
		not after_removal.any(func(entry:Dictionary)->bool:return str(entry.id)=="test-future-catalog-car"))
	# Testing Map intentionally has no authored dealers. Test a genuine
	# placed shop in the disposable running world and retain missing-site
	# coverage above, without altering the immutable published source.
	var sites: Array[Dictionary]=preload("res://tests/fixtures/placed_dealers.gd").place_two(game.ground,game.dealership_world)
	check("purpose_built_dealership_fixture_placed",sites.size()==2)
	dash.show_section("cars")
	var row: Dictionary={}
	for candidate in dash.car_rows:
		if not game.dealership_world.get_site(str(candidate.entry.dealership_id)).is_empty():
			row=candidate
			break
	if row.is_empty():
		check("catalog_contains_car_with_placed_dealer",false)
		quit(1)
		return
	var selected: Dictionary=row.entry
	var dealer: Dictionary=game.dealership_world.get_site(str(selected.dealership_id))
	check("each_car_row_shows_live_price_and_actual_dealer",
		dealer.size()>0 and
		(row.row as Button).get_node("CarPrice").text==
			"$"+dash._money(int(selected.price_usd)) and
		(row.row as Button).get_node("CarDealer").text==str(dealer.name))
	(row.row as Button).pressed.emit()
	var car_destination: Vector2=Vector2(
		float(dealer.parking_m[0]),float(dealer.parking_m[1]))
	check("select_car_sets_road_routed_waypoint_to_its_real_dealership",
		hud.waypoints.active and
		hud.waypoints.destination_m.distance_to(car_destination)<0.01 and
		hud.waypoints.destination_name==str(dealer.name) and
		dash.section=="map" and paused)
	dash.show_section("events")
	dash._set_event_filter("challenges")
	check("unimplemented_challenges_are_not_fabricated",
		dash.event_rows.is_empty() and dash.events_list.get_node_or_null("NoEvents")!=null)
	dash._set_event_filter("all")
	check("changing_tabs_does_not_lose_real_events",dash.event_rows.size()>0)
	dash._navigate("more")
	var more: Control=dash.content.get_node("MoreRow_0")
	(more.get_node("MoreAction") as Button).pressed.emit()
	check("multiplayer_still_accessible",
		pause.menu_state=="multiplayer" and not dash.visible)
	check("multiplayer_suspends_pause_map_render",
		dash.detail_render.render_target_update_mode == SubViewport.UPDATE_DISABLED and
		dash.detail_view.process_mode == Node.PROCESS_MODE_DISABLED)
	pause.back_to_pause()
	dash.nav_buttons["settings"].pressed.emit()
	check("settings_still_accessible",
		pause.menu_state=="settings" and pause.settings_screen.visible)
	check("settings_suspend_pause_map_render",
		dash.detail_render.render_target_update_mode == SubViewport.UPDATE_DISABLED and
		dash.detail_view.process_mode == Node.PROCESS_MODE_DISABLED)
	pause.back_to_pause()
	dash.show_section("upgrades")
	var overlay=game.quick_upgrades
	var open_btn: Button=dash.content.get_node("UpgradeInfo/LaunchUpgrades")
	check("upgrades_use_existing_real_overlay",not open_btn.disabled)
	if not open_btn.disabled:
		open_btn.pressed.emit()
		check("upgrades_open_without_two_pauses",
			paused and not pause.overlay.visible and overlay.overlay.visible)
		overlay.close_menu()
	pause.pause_game()
	dash.nav_buttons["resume"].pressed.emit()
	check("resume_from_navigation_unpauses",
		not paused and not pause.overlay.visible and
		dash.detail_render.render_target_update_mode == SubViewport.UPDATE_DISABLED)
	game.queue_free()
	paused=false
	print("PAUSE HUB LAYOUT: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
