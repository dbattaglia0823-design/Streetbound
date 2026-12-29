extends SceneTree
## Real storefront placement, independent dealer stock, persistence, purchases,
## map POIs and ownership-gated garage access.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const DealerConfig = preload("res://scripts/world/dealership_config.gd")
const Pavement = preload("res://scripts/world/dealership_pavement.gd")
const LivingRules=preload("res://scripts/world/living_world_rules.gd")
const PPM := 20.0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passed else "FAIL",name,detail])
	if not passed:
		failures.append(name)


func site_position(site: Dictionary, key: String = "parking_m") -> Vector2:
	var raw: Array = site[key]
	return Vector2(float(raw[0]),float(raw[1]))


func run() -> void:
	var definitions: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/dealerships.json"))
	check("shop_templates_valid_json", definitions is Dictionary)
	var all_cars: Array[Dictionary] = Catalog.all()
	var raw_prices: Dictionary = {}
	for path in [Catalog.CATALOG_PATH,Catalog.ADDITIONS_PATH]:
		var raw: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
		for row in raw.vehicles:raw_prices[str(row.id)]=int(row.price_usd)
	var valid_pricing:=true
	var by_reference:=all_cars.duplicate()
	by_reference.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return int(a.reference_price_usd)<int(b.reference_price_usd))
	var previous_price:=0
	for entry in by_reference:
		var original: int=int(raw_prices.get(str(entry.id),0))
		var first_price:=roundi(original*1.8)
		var previous_curve:=roundi(first_price*1.3) if first_price<1000000 else first_price
		var observed:=int(entry.price_usd)
		valid_pricing=valid_pricing and original>0 and int(entry.reference_price_usd)==original and observed==Catalog.game_price_usd(original) and observed>=previous_price and observed<=previous_curve
		if original<=150000:valid_pricing=valid_pricing and observed==previous_curve
		previous_price=observed
	check("all_catalog_prices_monotonic_preserve_reference_and_reduce_only_high_band",valid_pricing)
	check("smooth_monotonic_marginal_pricing_anchors",
		Catalog.game_price_usd(150000)==351000 and Catalog.game_price_usd(300000)==546000 and
		Catalog.game_price_usd(1000000)==1141000 and Catalog.game_price_usd(5000000)==2541000 and
		Catalog.game_price_usd(40000000)==6741000 and
		Catalog.game_price_usd(555555)<=Catalog.game_price_usd(555556))
	check("catalog_cache_does_not_compound_vehicle_prices",int(Catalog.find_by_id("ford-fiesta").price_usd)==21060 and int(Catalog.find_by_id("ford-fiesta").reference_price_usd)==9000)
	var counted: Dictionary = {}
	var valid_prices := true
	var exact_stock := true
	var all_building_images := true
	for definition in definitions.get("shops",[]):
		var shop: Dictionary = definition
		counted[str(shop.id)] = 0
		all_building_images = all_building_images and ResourceLoader.exists(str(shop.texture))
	for item in all_cars:
		var shop_id := str(item.get("dealership_id",""))
		exact_stock = exact_stock and counted.has(shop_id)
		if counted.has(shop_id):
			counted[shop_id] = int(counted[shop_id]) + 1
		valid_prices = valid_prices and int(item.get("price_usd",0)) >= 4500
	var example: Dictionary=DealerConfig.defaults()[0]
	var manual: Dictionary=example.duplicate(true)
	manual["inventory_mode"]="manual"
	manual["inventory"]=[str(all_cars[0].id)]
	check("dealership_manual_inventory_uses_live_catalog",
		DealerConfig.available_inventory(manual).size()==1 and
		DealerConfig.sells(manual,str(all_cars[0].id)))
	check("dealership_inventory_rejects_unknown_vehicle_ids",
		not DealerConfig.sells(manual,"not-a-real-car"))
	var example_lot: Dictionary={"setback_m":55.0,"lot_width_m":44.0,
		"lot_depth_m":24.0}
	check("drive_in_area_can_be_resized",
		Pavement.lot_rect(example_lot).size==Vector2(44,24) and
		Pavement.entrance_polygon(example_lot).size()==4)
	check("all_10_buildings_have_images", all_building_images)
	check("all_cars_have_valid_prices", all_cars.size() >= 89 and valid_prices)
	check("all_playable_cars_have_exactly_one_dealership",exact_stock)
	check("each_dealer_has_stock", counted.size() == 10 and \
		counted.values().all(func(n: Variant): return int(n)>0),counted)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var car: VehicleController2D = main.vehicle
	car.set_physics_process(false)
	var manager: Node2D = main.dealership_world
	var menu: CanvasLayer = main.dealership_menu
	var garage: CanvasLayer = main.get_node("VehicleSelector")
	var world: MorrowCoast = main.ground
	if is_instance_valid(world.living_world):
		world.living_world.persist=false
		world.living_world.seconds=12.0*3600
		world.living_world.set_process(false)
	check("dealership_world_and_shop_menu_active",
		manager != null and menu != null and main.vehicle_ownership != null)
	if manager == null or menu == null:
		quit(1)
		return
	# Active world uses authored marker shops, not automatic stock
	# geometry. Place two independent storefront test definitions on
	# clear actual roadside geometry, entirely in memory.
	check("legacy_templates_are_not_automatically_placed",manager.sites.is_empty())
	preload("res://tests/fixtures/placed_dealers.gd").place_two(world,manager)
	check("all_dealer_sites_resolve_to_real_roadside_land",
		manager.sites.size() == 2,manager.sites.size())
	check("one_pavement_layer_per_dealer", manager.pavement_nodes.size() == manager.sites.size())
	var centres: Array[Vector2] = []
	var well_spaced := true
	var all_in_bounds := true
	var accessible := true
	var mapped := true
	for site in manager.sites:
		var shop: Dictionary = site
		var position := site_position(shop,"center_m")
		var parking := site_position(shop)
		var road_point := site_position(shop, "road_m")
		var roadward := (road_point - position).normalized()
		# Draw order is global across streamed chunks, not dependent on
		# which chunk the road and dealership happen to belong to.
		var entry_road: Dictionary = world.nearest_road_at(road_point * PPM, 12.0)
		check("dealer_road_access_exists_" + str(shop.id),
			not entry_road.is_empty() and
			str(entry_road.get("road_name", "")) == str(shop.road_name))
		var rendering_order_ok := true
		for streamed_chunk in world.chunks.values():
			for painted in streamed_chunk.get_children():
				if painted.get_script() == preload("res://scripts/world/coast_roads.gd") and int(painted.render_stage) in [1,4] and painted.road_batches.any(func(batch):return int(batch.road.id)==int(shop.road_id)):
					rendering_order_ok = rendering_order_ok and painted.z_index > 1
		check("road_surface_above_lot_" + str(shop.id), rendering_order_ok)
		# Follow the actual entry line from roadside to the browse zone.
		# Every sample should be drivable asphalt, with no unpaved gap.
		var continuous_entry := true
		for portion in [0.10, 0.25, 0.50, 0.75, 0.90]:
			var sampled: Vector2 = road_point.lerp(parking, float(portion))
			continuous_entry = continuous_entry and \
				str(world.surface_at(sampled * PPM).name) == "ASPHALT"
		check("dealership_driveway_continuous_" + str(shop.id), continuous_entry)
		check("road_entrance_aligned_" + str(shop.id),
			absf((parking - road_point).normalized().dot(roadward) + 1.0) < 0.02)
		var local_front := Vector2.UP.rotated(float(shop.rotation))
		check("storefront_faces_road_" + str(shop.id),
			local_front.dot(roadward) > 0.98 and
			is_equal_approx(float(shop.art_rotation), PI))
		var pavement_found: bool = manager.pavement_nodes.any(func(p: Node2D) -> bool:
			return str(p.site.id) == str(shop.id) and p.z_index == 1 and \
				p.material == preload("res://scripts/world/scenery_cutout.tres"))
		check("lot_paints_below_road_" + str(shop.id), pavement_found)
		var storefront_found: bool = manager.shop_nodes.any(func(n: Node2D) -> bool:
			return str(n.site.id) == str(shop.id) and n.z_index == 6 and \
				absf(wrapf((n.get_node("DealershipArtwork") as Sprite2D).rotation
					- float(shop.art_rotation), -PI, PI)) < 0.001)
		check("art_faces_entrance_" + str(shop.id), storefront_found)
		# Sign sits above the showroom sprite rather than disappearing
		# behind its image on the same z-layer.
		check("visible_storefront_sign_" + str(shop.id),
			manager.shop_nodes.any(func(n: Node2D) -> bool:
				return str(n.site.id) == str(shop.id) and \
					n.get_node_or_null("DealershipSign") is Panel and \
					n.get_node("DealershipSign").z_index > 0))
		for other in centres:
			if other.distance_to(position) < 92.0:
				well_spaced = false
		centres.append(position)
		all_in_bounds=all_in_bounds and Rect2(Vector2.ZERO,Vector2(world.data.size[0],world.data.size[1])).has_point(position)
		# Legacy showrooms should retain short road access; authored,
		# extended lots can have longer paved driveways.
		var approach_limit: float=90.0 if shop.has("x") or shop.has("lot_depth_m") else 55.0
		var approach_distance: float=road_point.distance_to(parking)
		var approach_ok:=approach_distance<approach_limit
		check("dealer_road_approach_distance_"+str(shop.id),approach_ok,
			"%.1f / %.1f m"%[approach_distance,approach_limit])
		accessible = accessible and approach_ok
		mapped = mapped and world.data.pois.any(func(p: Dictionary) -> bool:
			return str(p.get("name","")) == str(shop.name) and \
				str(p.get("category","")).contains("DEALERSHIP"))
		check("building_asset_loaded_" + str(shop.id),
			manager.shop_nodes.any(func(n: Node2D) -> bool:
				return str(n.site.id) == str(shop.id) and \
					n.get_node_or_null("DealershipArtwork") != null))
	check("shops_are_not_overlapping",well_spaced)
	check("explicit_dealerships_remain_in_authored_bounds",all_in_bounds)
	check("shops_have_drivable_roadside_aprons",accessible)
	check("all_shops_visible_on_atlas",mapped)
	menu.open_menu()
	check("cannot_shop_remotely",not menu.overlay.visible)
	var starter := Ownership.new(false)
	check("new_player_starts_with_one_vehicle_and_funds",
		starter.owned_count() == 1 and starter.owns(Ownership.STARTER_ID) and \
		starter.balance == Ownership.STARTING_CASH)
	check("invalid_vehicle_id_cannot_be_bought",starter.purchase("unknown-car") == "unknown")
	check("negative_money_grant_is_rejected",not starter.credit(-100))
	var budget: Dictionary = manager.get_site("budget")
	check("budget_dealer_exists",not budget.is_empty())
	if budget.is_empty():
		quit(1)
		return
	menu.economy = starter
	main.vehicle_ownership = starter
	garage.inventory = starter
	car.global_position = site_position(budget)*PPM
	car.linear_velocity = Vector2(7.0,0.0)
	check("above_15_mph_cannot_browse",not manager.can_browse(budget) and manager.parking_prompt().contains("15 MPH"))
	menu.open_menu()
	check("too_fast_car_cannot_enter_dealer",not menu.overlay.visible)
	car.linear_velocity = Vector2(6.7056,0.0)
	check("at_15_mph_can_browse_dealership",manager.can_browse(budget))
	car.linear_velocity = Vector2(4.0,0.0)
	check("rolling_car_can_browse_dealership",manager.can_browse(budget))
	menu.open_menu()
	check("rolling_car_opens_dealership_paused",menu.overlay.visible and paused)
	menu.close_menu()
	car.linear_velocity = Vector2.ZERO
	car.velocity = Vector2.ZERO
	check("stopped_customer_can_browse",manager.can_browse(budget))
	var off_lot: Vector2 = site_position(budget, "center_m") + \
		Vector2(19.0,-17.0).rotated(float(budget.rotation))
	car.global_position = off_lot * PPM
	check("must_be_on_real_forecourt_not_grass_to_shop",
		not manager.can_browse(budget))
	car.global_position = site_position(budget) * PPM
	check("dealership_parking_is_asphalt",
		str(world.surface_at(car.global_position).name) == "ASPHALT")
	menu.open_menu()
	check("budget_shop_opens_paused_with_its_stock",
		menu.overlay.visible and paused and menu.cards.size() == counted.budget,
		menu.cards.size())
	await process_frame
	await process_frame
	check("dealer_header_uses_separate_class_and_finance_panel",
		menu.heading.text==str(budget.name).to_upper() and
		menu.tier_label.text.contains(str(budget.tier).to_upper()) and
		menu.finance_panel.is_ancestor_of(menu.wallet) and
		menu.finance_panel.is_ancestor_of(menu.driver_level) and
		menu.wallet.text==Ownership.dollars(starter.balance) and
		not menu.wallet.text.contains("OWNED"))
	var bounds: Rect2=menu.scroll.get_global_rect()
	var cards_fit:=true
	for item in menu.cards:
		var card: Control=item.panel
		cards_fit=cards_fit and card.get_global_rect().end.x<=bounds.end.x+1.0
	check("dealership_cards_fit_horizontal_scroll_viewport",cards_fit,bounds)
	var adaptive:=true
	for width in [640.0,800.0,1024.0,1440.0,1920.0,2560.0]:
		var cols: int=menu.stock_columns(width)
		adaptive=adaptive and cols>=1 and cols*266.0+(cols-1)*12.0<=width-56.0-24.0
	check("dealer_grid_reserves_margins_gaps_and_scrollbar",adaptive)
	var reference_labels := true
	for item in menu.cards:
		var card: Control = item.panel
		var entry: Dictionary = item.entry
		var trim: Label = card.find_child("ReferenceTrim",true,false) as Label
		var basis: Label = card.find_child("PriceBasis",true,false) as Label
		reference_labels = reference_labels and trim != null and basis != null
		if trim != null and basis != null:
			reference_labels = reference_labels and \
				trim.text == Catalog.reference_label(entry) and \
				basis.text == "REF. " + Catalog.price_basis_label(entry) and \
				card.tooltip_text.contains(str(entry.get("reference_price_note",""))) and \
				card.tooltip_text.contains(Ownership.dollars(int(entry.reference_price_usd))) and \
				card.find_child("PurchasePrice",true,false).text==Ownership.dollars(int(entry.price_usd))
	check("dealer_cards_show_year_trim_and_honest_price_basis",reference_labels)
	var first_display_order := true
	for i in menu.cards.size():
		first_display_order = first_display_order and menu.grid.get_child(i) == menu.cards[i].panel
	check("rendered_grid_matches_sorted_card_order", first_display_order)
	var all_dealers_sorted := true
	var prices_and_ties_sorted := true
	for shop in manager.sites:
		menu._active_shop = shop
		menu._rebuild_cards()
		all_dealers_sorted = all_dealers_sorted and menu.cards.size() == int(counted[str(shop.id)])
		for index in range(1, menu.cards.size()):
			var older: Dictionary = menu.cards[index - 1].entry
			var newer: Dictionary = menu.cards[index].entry
			var old_price := int(older.price_usd)
			var new_price := int(newer.price_usd)
			prices_and_ties_sorted = prices_and_ties_sorted and old_price <= new_price
			if old_price == new_price:
				var old_name := str(older.display_name).to_lower()
				var new_name := str(newer.display_name).to_lower()
				prices_and_ties_sorted = prices_and_ties_sorted and (
					old_name < new_name or (old_name == new_name and str(older.id) < str(newer.id)))
	check("all_dealerships_keep_full_stock",all_dealers_sorted)
	check("every_dealership_sorted_cheapest_to_priciest_with_stable_ties",prices_and_ties_sorted)
	menu._active_shop = budget
	menu._rebuild_cards()
	menu._filter("ford")
	var filtered_sorted := true
	var prior_filtered_price := -1
	for item in menu.cards:
		if (item.panel as Control).visible:
			var current_price := int((item.entry as Dictionary).price_usd)
			filtered_sorted = filtered_sorted and current_price >= prior_filtered_price
			prior_filtered_price = current_price
	check("search_keeps_price_order",filtered_sorted and prior_filtered_price >= 0)
	menu._filter("")
	var buy_entry := Catalog.find_by_id("ford-fiesta")
	check("budget_car_has_reachable_price",
		int(buy_entry.price_usd) <= starter.balance)
	var price_probe:=Ownership.new(false)
	price_probe.balance=int(buy_entry.price_usd)-1
	var rejected_balance: int=price_probe.balance
	var rejected_purchase: String=price_probe.purchase(str(buy_entry.id))
	check("markup_enforced_at_purchase_not_just_in_ui",
		rejected_purchase=="insufficient" and not price_probe.can_afford(buy_entry) and
		not price_probe.owns(str(buy_entry.id)) and price_probe.balance==rejected_balance,rejected_purchase)
	price_probe.balance=int(buy_entry.price_usd)
	check("exact_adjusted_price_can_purchase",
		price_probe.can_afford(buy_entry) and price_probe.purchase(str(buy_entry.id))=="purchased" and
		price_probe.balance==0 and price_probe.owns(str(buy_entry.id)))
	var before := starter.balance
	menu._purchase(str(buy_entry.id))
	check("buy_deducts_correct_amount",
		starter.balance == before - int(buy_entry.price_usd),starter.balance)
	check("purchase_unlocks_owned_vehicle",starter.owns(str(buy_entry.id)))
	check("purchase_feedback_guides_to_owned_garage_and_map",menu.feedback.text.contains("owned garage") and menu.feedback.text.contains("Map > Garages") and not menu.feedback.text.contains("Laurel") and menu.feedback.tooltip_text==menu.feedback.text,menu.feedback.text)
	var still_sorted := true
	for i in range(1,menu.cards.size()):
		still_sorted = still_sorted and int((menu.cards[i-1].entry as Dictionary).price_usd) <= int((menu.cards[i].entry as Dictionary).price_usd)
	check("purchase_does_not_reorder_or_hide_vehicles",still_sorted and menu.cards.size()==int(counted.budget))
	check("repeated_purchase_cannot_charge_again",
		starter.purchase(str(buy_entry.id)) == "owned" and \
		starter.balance == before-int(buy_entry.price_usd))
	check("cannot_buy_outside_this_dealer",
		not starter.owns("bugatti-chiron") and \
		str(Catalog.find_by_id("bugatti-chiron").dealership_id) != str(budget.id))
	var own_action_disabled := false
	for item in menu.cards:
		if str((item.entry as Dictionary).id) == str(buy_entry.id):
			own_action_disabled = (item.action as Button).disabled and \
				(item.action as Button).text.contains("OWNED")
	check("shop_shows_owned_status_after_purchase",own_action_disabled)
	menu.close_menu()
	check("leaving_shop_restores_driving",not paused and not menu.overlay.visible)
	# The same actual marker controller must explain closed hours even
	# when a saved map marker carries an empty or custom description.
	var marker_controller:Node=main.authored_map_markers
	var marker_snapshot:Array[Dictionary]=marker_controller.markers.duplicate()
	var centre:=car.global_position/PPM
	var fixture_shop:Dictionary={"id":"qa-closed-shop","type":"dealership","name":"QA Shop","x":centre.x,"y":centre.y,"properties":{"description":"","dealer_inventory":["ford-fiesta"]}}
	marker_controller.markers.assign([fixture_shop])
	var time_controller:Node=world.living_world
	time_controller.seconds=23.0*3600.0
	marker_controller.activate()
	check("closed_authored_shop_has_opening_hours_not_empty_dialog",marker_controller.panel.visible and marker_controller.message.text.contains(LivingRules.dealership_hours_text()) and marker_controller.message.text.contains("closed"))
	marker_controller._close_travel()
	fixture_shop.properties.description="Specialist showroom"
	marker_controller.activate()
	check("closed_shop_preserves_description_after_actual_reason",marker_controller.panel.visible and marker_controller.message.text.contains(LivingRules.dealership_hours_text()) and marker_controller.message.text.contains("Specialist showroom"))
	marker_controller._close_travel()
	time_controller.seconds=12.0*3600.0
	marker_controller.activate()
	check("authored_shop_opens_for_browsing_during_displayed_hours",menu.overlay.visible and not marker_controller.panel.visible)
	menu.close_menu()
	# Exercise actual time-skip access against a custom footprint beyond
	# the old hard-coded 12 m circle and retain boundary/ownership gates.
	var original_garage:Node=time_controller.garage
	var original_home:Dictionary=time_controller.home
	time_controller.garage=null
	time_controller.home={}
	var fixture_garage:Dictionary={"id":"qa-rest-garage","type":"garage","name":"QA Garage","x":centre.x,"y":centre.y,"properties":{"garage_default":true,"interaction_shape":"custom","interaction_points":[[-25,-10],[25,-10],[25,20],[-25,20]]}}
	marker_controller.markers.assign([fixture_garage])
	car.global_position=(centre+Vector2(15,5))*PPM
	check("rest_allowed_throughout_owned_custom_garage",time_controller.rest_location()=="QA Garage" and time_controller._allowed())
	car.global_position=(centre+Vector2(0,-11))*PPM
	check("rest_rejected_outside_custom_garage_even_within_legacy_radius",time_controller.rest_location().is_empty())
	car.global_position=(centre+Vector2(15,5))*PPM
	fixture_garage.properties.garage_default=false
	fixture_garage.properties.garage_requires_purchase=true
	fixture_garage.properties.garage_price=1000
	check("rest_rejected_at_unowned_custom_garage",time_controller.rest_location().is_empty())
	marker_controller.markers.assign(marker_snapshot)
	time_controller.garage=original_garage
	time_controller.home=original_home
	car.global_position=centre*PPM
	check("garage_rejects_unowned_vehicle_switch",
		not starter.owns("bugatti-chiron"))
	# Buying never changes the active car automatically: the owned car is
	# equipped only when the driver returns to an authored garage.
	check("purchase_does_not_auto_equip",starter.active_id == Ownership.STARTER_ID)
	var garage_marker: Dictionary={}
	for marker in main.authored_map_markers.markers:
		if str(marker.type)=="garage":garage_marker=marker;break
	check("active_map_has_authored_garage_marker",not garage_marker.is_empty())
	if garage_marker.is_empty():quit(1);return
	car.global_position=Vector2(float(garage_marker.x),float(garage_marker.y))*PPM
	car.linear_velocity = Vector2.ZERO
	garage.open_menu()
	check("garage_only_shows_owned_entries",
		garage.overlay.visible and \
		garage.cards.filter(func(a: Dictionary) -> bool: return \
			(a.button as Button).visible).size() == 2)
	var old_location := car.global_position
	garage._choose(buy_entry)
	check("owned_vehicle_can_be_equipped_at_garage",
		starter.active_id == str(buy_entry.id) and not paused and \
		car.global_position.distance_to(old_location)<0.1)
	# Verify genuine save/reload, restoring any preexisting user save afterwards.
	var file_path := Ownership.SAVE_PATH
	var had_save := FileAccess.file_exists(file_path)
	var old_data := FileAccess.get_file_as_string(file_path) if had_save else ""
	var recorded := Ownership.new(false)
	recorded.balance = 56000
	recorded.owned[str(buy_entry.id)] = true
	recorded.active_id = str(buy_entry.id)
	recorded.persist_enabled = true
	check("ownership_can_be_written_to_disk",recorded.save())
	var restored := Ownership.new()
	check("ownership_funds_and_car_survive_reload",
		restored.balance == recorded.balance and restored.owns(str(buy_entry.id)) and \
		restored.active_id == str(buy_entry.id))
	if had_save:
		var f := FileAccess.open(file_path,FileAccess.WRITE)
		if f != null:
			f.store_string(old_data)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file_path))
	main.queue_free()
	await process_frame
	await process_frame
	print("DEALERSHIP / OWNERSHIP INTEGRATION: ",
		"PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
