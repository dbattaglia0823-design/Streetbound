extends SceneTree
## Actual published game, normal authored showroom/garage entry and UI
## bounds at desktop and smaller viewport sizes. Never writes player saves.
const Publication=preload("res://scripts/world/world_publication.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
var failures:=0
var capture_dir:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func settle(frames:int=5)->void:
	for i in frames:await process_frame
func capture(label:String)->void:
	if capture_dir.is_empty():return
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	check("screenshot_"+label,not shot.is_empty() and shot.save_png(capture_dir.path_join(label+".png"))==OK)
func panel_matches(panel:Control,data:Dictionary,basis:String)->bool:
	if not is_instance_valid(panel):return false
	var title:Label=panel.find_child("RatingBasis",true,false)
	if title==null or not title.text.begins_with(basis):return false
	for key in Stats.KEYS:
		var value:Label=panel.find_child("Rating_"+key,true,false)
		var bar:ProgressBar=panel.find_child("Bar_"+key,true,false)
		if value==null or bar==null or value.text!="%.1f"%data.ratings[key] or not is_equal_approx(float(bar.value),float(data.ratings[key])):return false
	return true
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	capture_dir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	root.size=Vector2i(1440,900)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):quit(1);return
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await settle(30)
	check("published_game_no_persistence",game.ground.initialization_complete and not game.vehicle_ownership.persist_enabled)
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var economy=game.vehicle_ownership
	# Create disposable owned-car examples in the isolated in-memory profile.
	for id in ["ford-fiesta","audi-rs3","mazda-rx-8","bugatti-chiron","ford-f150"]:
		economy.owned[id]=true
	economy.upgrade_inventory.append(Parts.make_item("supercharger-roots-common","up-qa-blower"))
	economy.upgrade_inventory.append(Parts.make_item("engine-street-common","up-qa-compare"))
	economy.upgrade_inventory.append(Parts.make_item("engine-high-rpm-legendary","up-qa-preview"))
	economy.upgrade_inventory.append(Parts.make_item("tires-grip-common","up-qa-tires-current"))
	economy.upgrade_inventory.append(Parts.make_item("tires-drift-legendary","up-qa-tires-preview"))
	economy.upgrade_inventory.append(Parts.make_item("suspension-grip-common","up-qa-susp-current"))
	economy.upgrade_inventory.append(Parts.make_item("suspension-drift-legendary","up-qa-susp-preview"))
	economy.upgrade_loadouts[economy.active_id]={"engine":"up-qa-compare","tires":"up-qa-tires-current","suspension":"up-qa-susp-current"}
	var fitted:=Catalog.make_configuration(Catalog.find_by_id(economy.active_id))
	economy.apply_car_upgrades(fitted,economy.active_id)
	car.config=fitted
	game.ground.living_world.set("seconds",43200.0)
	var marker_source:Node=game.authored_map_markers
	var dealer_marker:Dictionary={}
	var garage_marker:Dictionary={}
	for marker in marker_source.markers:
		if str(marker.get("id",""))=="marker-starter-dealer":dealer_marker=marker
		if str(marker.get("id",""))=="marker-home":garage_marker=marker
	check("authored_service_markers_found",not dealer_marker.is_empty() and not garage_marker.is_empty())
	car.global_position=Vector2(dealer_marker.x,dealer_marker.y)*20
	car.linear_velocity=Vector2.ZERO
	marker_source.activate()
	await settle(30)
	var dealer=game.dealership_menu
	check("actual_dealership_open",dealer.overlay.visible and dealer.cards.size()>=5,dealer.cards.size())
	var all_stock:=true
	for item in dealer.cards:
		all_stock=all_stock and panel_matches(item.performance,Stats.stock(item.entry),"STOCK")
	check("every_visible_showroom_card_has_factory_ratings",all_stock)
	check("stock_showroom_spotlight",panel_matches(dealer.spotlight.ratings,Stats.stock(dealer.cards[0].entry),"STOCK"))
	await capture("01_dealership")
	root.size=Vector2i(960,600)
	await settle(12)
	var fit:=true
	for item in dealer.cards:
		fit=fit and item.panel.get_global_rect().end.x<=dealer.scroll.get_global_rect().end.x+1.0
	check("compact_dealership_cards_visible_without_spotlight",fit and not dealer.spotlight.panel.visible,[root.size,dealer.get_viewport().get_visible_rect().size,dealer.spotlight.panel.visible,dealer.grid.columns])
	await capture("02_dealership_compact")
	# Reopening the identical actual showroom must retain controls but not
	# stale ownership, balance, level or tuned card status.
	var reuse_index:=0
	for index in dealer.cards.size():
		if not economy.owns(str(dealer.cards[index].entry.id)):reuse_index=index;break
	var reusable:Dictionary=dealer.cards[reuse_index]
	var panel_id:int=reusable.panel.get_instance_id()
	var id:=str(reusable.entry.id)
	var original_owned:bool=economy.owns(id)
	var original_balance:int=economy.balance
	dealer.close_menu()
	economy.owned[id]=true
	economy.changed.emit()
	root.size=Vector2i(1440,900)
	await settle()
	marker_source.activate()
	await settle(8)
	check("same_showroom_retains_card_identity_but_refreshes_owned",dealer.overlay.visible and dealer.cards[reuse_index].panel.get_instance_id()==panel_id and dealer.cards[reuse_index].action.disabled and dealer.cards[reuse_index].action.text.contains("OWNED"))
	if not original_owned:
		economy.owned.erase(id)
		economy.balance=0
		economy.changed.emit()
		check("retained_card_rechecks_wallet_and_ownership",dealer.cards[reuse_index].action.disabled and not dealer.cards[reuse_index].action.text.contains("OWNED"))
	economy.balance=original_balance
	economy.changed.emit()
	dealer.close_menu()
	await settle()
	car.global_position=Vector2(garage_marker.x,garage_marker.y)*20
	car.linear_velocity=Vector2.ZERO
	marker_source.activate()
	await settle(20)
	var selector=game.get_node("VehicleSelector")
	check("actual_garage_open",selector.overlay.visible and selector.cards.size()>=5,selector.cards.size())
	var all_fitted:=true
	for item in selector.cards:
		all_fitted=all_fitted and panel_matches(item.performance,Stats.fitted(item.entry,economy),"FITTED")
	check("all_owned_cards_have_actual_installed_build_ratings",all_fitted)
	var tuned:=Stats.measure(fitted)
	var stock:=Stats.stock(Catalog.find_by_id(economy.active_id))
	check("real_part_affects_rated_crank_values",tuned.power_hp>stock.power_hp)
	check("garage_spotlight_reads_fitted_not_factory",panel_matches(selector.spotlight.ratings,tuned,"FITTED"))
	var active_card:Dictionary={}
	for item in selector.cards:
		if str(item.entry.id)==economy.active_id:active_card=item;break
	var old_signature:Array=active_card.get("build_signature",[]).duplicate(true)
	economy.upgrade_loadouts[economy.active_id].engine="up-qa-preview"
	economy.changed.emit()
	var changed_stats:=Stats.fitted(Catalog.find_by_id(economy.active_id),economy)
	check("garage_cache_invalidates_actual_installed_build",not active_card.is_empty() and active_card.build_signature!=old_signature and panel_matches(active_card.performance,changed_stats,"FITTED"))
	economy.upgrade_loadouts[economy.active_id].engine="up-qa-compare"
	economy.changed.emit()
	check("garage_cache_restores_exact_previous_fitted_ratings",panel_matches(active_card.performance,tuned,"FITTED"))
	await capture("03_garage")
	root.size=Vector2i(960,600)
	await settle(12)
	check("compact_garage_card_ratings_retained",not selector.spotlight.panel.visible and panel_matches(selector.cards[0].performance,Stats.fitted(selector.cards[0].entry,economy),"FITTED"),[root.size,selector.spotlight.panel.visible,selector.grid.columns])
	await capture("04_garage_compact")
	selector.close_menu()
	root.size=Vector2i(1440,900)
	await settle()
	game.pause_menu.pause_game()
	await settle(8)
	var dashboard=game.pause_menu.dashboard
	check("actual_current_car_pause_panel",panel_matches(dashboard.current_performance,tuned,"FITTED"))
	await capture("05_pause_current")
	dashboard.show_section("cars")
	await settle(12)
	var rows_ok:bool=not dashboard.car_rows.is_empty()
	for row in dashboard.car_rows:
		rows_ok=rows_ok and row.row.get_node("CarRatings").text==Stats.summary(Stats.stock(row.entry))
	check("global_car_catalog_all_rows_show_six_stock_values",rows_ok)
	await capture("06_car_catalog")
	game.pause_menu.resume_game()
	game.quick_upgrades.open_menu()
	await settle(12)
	check("fitted_stats_available_in_upgrade_lab",game.quick_upgrades.overlay.visible and game.quick_upgrades.current_performance.is_visible_in_tree() and panel_matches(game.quick_upgrades.current_performance,tuned,"FITTED"))
	check("current_stats_are_not_hidden_under_picker",game.quick_upgrades.current_car_panel.get_global_rect().end.y<game.quick_upgrades.picker_parts.get_parent().get_global_rect().position.y and game.quick_upgrades.current_car_panel.get_global_rect().end.x<=game.quick_upgrades.comparison_panel.get_global_rect().position.x)
	var physical:Label=game.quick_upgrades.current_performance.find_child("PhysicalNumbers",true,false)
	check("current_fitted_real_spec_metrics",physical.is_visible_in_tree() and physical.text==Stats.numbers(tuned).replace("\n","    •    "))
	check("fitted_strip_fits_panel_no_scroll",game.quick_upgrades.current_performance.get_global_rect().end.y<=game.quick_upgrades.current_car_panel.get_global_rect().end.y+1.0,[game.quick_upgrades.current_performance.get_global_rect(),game.quick_upgrades.current_car_panel.get_global_rect()])
	await capture("07a_current_fitted_inventory")
	var preview_button:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_preview")
	check("alternate_real_owned_part_has_preview",preview_button!=null)
	if preview_button!=null:preview_button.pressed.emit()
	await settle()
	var selected_part:=Parts.resolve_item(economy.get_upgrade_item("up-qa-preview"))
	var candidate_config:VehicleConfig=game.quick_upgrades._candidate_config(selected_part)
	var selected:=Stats.measure(candidate_config)
	check("preview_does_not_install_or_modify_active_car",economy.equipped_uid(economy.active_id,"engine")=="up-qa-compare" and is_equal_approx(car.config.engine_power_kw,fitted.engine_power_kw))
	var expected=preload("res://scripts/vehicle/upgrade_preview_stats.gd").changed_rows(fitted,candidate_config)
	var changes_ok:bool=game.quick_upgrades.picker.visible and game.quick_upgrades.comparison_change_labels.size()==expected.size()
	for row in expected:
		var field:Label=game.quick_upgrades.comparison_change_labels[row.key]
		changes_ok=changes_ok and field.is_visible_in_tree() and field.text=="%s → %s"%[row.before,row.after]
		changes_ok=changes_ok and field.get_rect().end.y<=game.quick_upgrades.comparison_changes.size.y+1.0
	check("actual_visible_part_picker_only_changed_values_no_scroll",changes_ok)
	check("unchanged_grip_weight_offroad_drift_hidden",not game.quick_upgrades.comparison_change_labels.has("grip") and not game.quick_upgrades.comparison_change_labels.has("weight") and not game.quick_upgrades.comparison_change_labels.has("offroad") and not game.quick_upgrades.comparison_change_labels.has("drift"))
	check("affected_engine_dyno_available_separately",game.quick_upgrades.comparison_dyno_toggle.visible and not game.quick_upgrades.comparison_dyno_panel.visible)
	game.quick_upgrades.comparison_dyno_toggle.pressed.emit()
	check("optional_dyno_opens_without_scroll",game.quick_upgrades.comparison_dyno_panel.visible and not game.quick_upgrades.comparison_changes.visible)
	game.quick_upgrades.comparison_dyno_toggle.pressed.emit()

	await capture("07_upgrade_lab")
	root.size=Vector2i(960,600)
	await settle(10)
	check("compact_part_picker_all_changes_inside_panel",game.quick_upgrades.comparison_changes.visible and game.quick_upgrades.comparison_change_labels.size()==expected.size())
	await capture("08_upgrade_compact")
	var same:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_compare")
	if same!=null:same.pressed.emit()
	await settle()
	check("already_installed_part_shows_no_performance_change",game.quick_upgrades.comparison_change_rows.is_empty() and game.quick_upgrades.comparison_empty.visible and not game.quick_upgrades.comparison_dyno_toggle.visible)
	await capture("09_upgrade_no_change")
	# Actual category selection and fitted replacement, with positive,
	# negative and neutral handling effects all shown at compact size.
	game.quick_upgrades.inventory_categories["tires"].pressed.emit()
	await settle()
	var tires:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_tires_preview")
	check("real_tire_part_category_preview",tires!=null)
	if tires!=null:tires.pressed.emit()
	await settle()
	var before_rows:Array=game.quick_upgrades.comparison_change_rows
	var negative:bool=before_rows.any(func(row:Dictionary)->bool:return row.direction<0)
	var positive:bool=before_rows.any(func(row:Dictionary)->bool:return row.direction>0)
	var neutral:bool=before_rows.any(func(row:Dictionary)->bool:return row.direction==0)
	check("actual_tire_replacement_shows_benefits_losses_and_tradeoffs",negative and positive and neutral and not game.quick_upgrades.comparison_dyno_toggle.visible,before_rows.size())
	check("tire_preview_does_not_install",economy.equipped_uid(economy.active_id,"tires")=="up-qa-tires-current")
	await capture("10_upgrade_tire_tradeoffs_compact")
	root.size=Vector2i(1440,900)
	await settle(8)
	game.quick_upgrades.inventory_categories["suspension"].pressed.emit()
	await settle()
	var suspension:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_susp_preview")
	check("real_suspension_part_category_preview",suspension!=null)
	if suspension!=null:suspension.pressed.emit()
	await settle()
	var fits:=true
	for label in game.quick_upgrades.comparison_change_labels.values():fits=fits and label.is_visible_in_tree() and label.get_rect().end.y<=game.quick_upgrades.comparison_changes.size.y+1.0
	check("actual_suspension_multiple_effects_visible_without_scroll",fits and game.quick_upgrades.comparison_change_rows.size()>=6,game.quick_upgrades.comparison_change_rows.size())
	await capture("11_upgrade_suspension_tradeoffs")
	game.quick_upgrades.inventory_categories["turbo"].pressed.emit()
	await settle()
	var blower:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_blower")
	check("owned_supercharger_visible_in_induction",blower!=null and Parts.slot_name("turbo")=="Induction")
	if blower!=null:blower.pressed.emit()
	await settle()
	var induction_rows:Dictionary=game.quick_upgrades.comparison_change_labels
	check("supercharger_preview_displays_mode_and_low_rpm_charge",induction_rows.has("boost_type") and induction_rows.has("boost_2000rpm") and induction_rows.has("engine_power_kw") and induction_rows.has("mass_kg"))
	check("preview_does_not_install_induction",economy.equipped_uid(economy.active_id,"turbo").is_empty())
	await capture("12_upgrade_supercharger")
	root.size=Vector2i(960,600)
	await settle(8)
	check("compact_induction_preview_affected_only",game.quick_upgrades.comparison_changes.visible and induction_rows.has("boost_type"))
	await capture("13_upgrade_supercharger_compact")
	game.quick_upgrades.inventory_categories["nitrous"].pressed.emit()
	await settle()
	check("empty_category_reports_select_part_not_fake_delta",game.quick_upgrades.comparison_change_rows.is_empty() and game.quick_upgrades.comparison_empty.text=="SELECT A PART TO COMPARE")
	# The last/unique item is saleable, but selecting it does not sell.
	game.quick_upgrades.inventory_categories["turbo"].pressed.emit()
	await settle()
	var sale_tile:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_blower")
	if sale_tile!=null:sale_tile.pressed.emit()
	await settle()
	var quote:int=economy.part_sale_price("up-qa-blower")
	var prior_cash:int=economy.balance
	check("unique_part_visible_sale_button",quote>0 and not game.quick_upgrades.duplicate_sell.disabled and game.quick_upgrades.duplicate_sell.text.begins_with("SELL PART"))
	game.quick_upgrades.duplicate_sell.pressed.emit()
	await settle()
	check("single_sale_requires_explicit_confirmation",game.quick_upgrades.confirmation.visible and economy.balance==prior_cash and not economy.get_upgrade_item("up-qa-blower").is_empty())
	await capture("14_unique_sale_confirmation")
	game.quick_upgrades.confirmation.canceled.emit()
	game.quick_upgrades.confirmation.hide()
	check("cancel_sale_retains_unique_uid_and_cash",economy.balance==prior_cash and not economy.get_upgrade_item("up-qa-blower").is_empty())
	game.quick_upgrades.duplicate_sell.pressed.emit()
	await settle()
	game.quick_upgrades.confirmation.confirmed.emit()
	game.quick_upgrades.confirmation.hide()
	await settle()
	check("confirmed_unique_sale_exact_uid_and_price",economy.get_upgrade_item("up-qa-blower").is_empty() and economy.balance==prior_cash+quote)
	game.quick_upgrades.inventory_categories["engine"].pressed.emit()
	await settle()
	var equipped:Button=game.quick_upgrades.picker_parts.get_node_or_null("Part_up_qa_compare")
	if equipped!=null:equipped.pressed.emit()
	await settle()
	check("equipped_part_cannot_sell_without_unequip",game.quick_upgrades.duplicate_sell.disabled and game.quick_upgrades.duplicate_sell.text=="UNEQUIP FIRST")
	var prior_power:float=car.config.engine_power_kw
	game.quick_upgrades.picker_remove.pressed.emit()
	await settle()
	check("existing_unequip_refreshes_live_fitted_physics",economy.equipped_uid(economy.active_id,"engine").is_empty() and car.config.engine_power_kw<prior_power and not economy.get_upgrade_item("up-qa-compare").is_empty())
	check("actual_visible_fitted_stats_refresh_after_unequip",panel_matches(game.quick_upgrades.current_performance,Stats.measure(car.config),"FITTED") and physical.text==Stats.numbers(Stats.measure(car.config)).replace("\n","    •    "))
	await capture("15_current_fitted_inventory_after_unequip")
	# Actual live resource metadata used by the online verified build apply
	# path triggers a strip refresh even without changing selected car ID.
	var saved_power:float=car.config.engine_power_kw
	car.config.engine_power_kw+=10.0
	car.set_meta("workshop_build","qa-host-confirmed-build")
	await settle()
	check("host_applied_config_key_refreshes_current_stats",panel_matches(game.quick_upgrades.current_performance,Stats.measure(car.config),"FITTED") and physical.text==Stats.numbers(Stats.measure(car.config)).replace("\n","    •    "))
	car.config.engine_power_kw=saved_power
	car.remove_meta("workshop_build")
	game.quick_upgrades.close_menu()
	# Open through the normal garage service and return via real controller B.
	car.global_position=Vector2(garage_marker.x,garage_marker.y)*20
	car.linear_velocity=Vector2.ZERO
	game.pause_menu.open_garage()
	await settle()
	check("actual_garage_can_open_upgrade_submenu",game.pause_menu.menu_state=="garage")
	game.pause_menu.open_garage_upgrades()
	await settle()
	check("garage_route_shows_only_current_inventory",game.quick_upgrades.overlay.visible and game.quick_upgrades.picker.is_visible_in_tree())
	var back:=InputEventJoypadButton.new()
	back.button_index=JOY_BUTTON_B;back.pressed=true
	root.push_input(back)
	back.pressed=false;root.push_input(back)
	await settle(12)
	check("controller_back_returns_to_originating_garage",not game.quick_upgrades.overlay.visible and game.pause_menu.menu_state=="garage" and paused)
	game.pause_menu.resume_game()
	quit(1 if failures else 0)
