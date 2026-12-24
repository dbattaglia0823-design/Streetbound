extends SceneTree
## Canonical tag coverage and real native card/filter interaction, isolated profile.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Meta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
var failures:=0
var capture_dir:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func settle(frames:int=8)->void:
	for i in frames:await process_frame
func capture(label:String)->void:
	if capture_dir.is_empty():return
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	check("capture_"+label,not shot.is_empty() and shot.save_png(capture_dir.path_join(label+".png"))==OK)
func select_filter(toolbar:Control,key:String,value:String)->bool:
	var option:OptionButton=toolbar.fields[key]
	for i in option.item_count:
		if str(option.get_item_metadata(i))==value:
			option.select(i)
			option.item_selected.emit(i)
			return true
	return false
func visible_ids(items:Array,node_key:String)->Array[String]:
	var ids:Array[String]=[]
	for item in items:
		if item[node_key].visible:ids.append(str(item.entry.id))
	return ids
func filter_is_clear(toolbar:Control)->bool:
	return toolbar.values().values().all(func(value):return str(value).is_empty())
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	capture_dir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	var catalog:=Catalog.all()
	var known:Dictionary=Meta.all_tags()
	check("exact_256_canonical_tagged_vehicles",catalog.size()==256 and known.size()==catalog.size() and catalog.all(func(e):return not Meta.tags(e).is_empty() and known.has(e.id)))
	var valid:=true
	for entry in catalog:
		var tags:=Meta.tags(entry)
		valid=valid and tags.size()==known[entry.id].size() and tags.size()<=5
		valid=valid and (("Electric" in tags)==(str(entry.reference_powertrain)=="electric")) and (("Hybrid" in tags)==(str(entry.reference_powertrain)=="hybrid"))
		valid=valid and Meta.stock_class(entry) in ["E","D","C","B","A","S"]
	check("all_tags_unique_powertrain_grounded_and_stock_class_valid",valid)
	var samples={"ford-f150":"Truck","lamborghini-urus":"SUV","bugatti-chiron":"Hypercar","ferrari-488-gtb":"Supercar","porsche-911":"Sports Car","dodge-challenger":"Muscle Car","audi-rs6-avante":"Wagon","bmw-m4":"Coupe","bmw-m3":"Performance Sedan","honda-civic-type-r":"Hot Hatch","subaru-impreza-wrx-sti":"Rally","audi-sport-quattro-s1":"Race Car","rolls-royce-dawn":"Convertible","mazda-mx-5-miata":"Roadster","bentley-batur":"Grand Tourer","tesla-plaid":"Electric","gmc-hummer-ev":"Truck"}
	check("curated_model_examples_match",samples.keys().all(func(id):return str(samples[id]) in Meta.tags(Catalog.find_by_id(id))))
	check("no_false_hypercar_from_game_kind","Hypercar" not in Meta.tags(Catalog.find_by_id("bentley-batur")) and "Hypercar" not in Meta.tags(Catalog.find_by_id("lamborghini-huracan")))
	var truck:=Catalog.find_by_id("ford-f150")
	var cls:=Meta.stock_class(truck)
	check("normalizes_case_hyphen_and_and_tokens",Meta.matches(truck,cls,"  FORD   F-150  truck ",{"brand":"Ford","tag":"Truck","class":cls,"drive":"AWD"},false,true))
	check("wrong_composed_filter_rejects",not Meta.matches(truck,cls,"Ford truck",{"brand":"Ford","tag":"SUV","class":cls},false,true))
	check("accents_fold",Meta.matches(Catalog.find_by_id("lamborghini-huracan"),"S","Huracán",{}))
	check("legacy_search_tokens_preserved",Meta.matches(truck,cls,"unowned AWD class:"+cls+" <999999999",{},false,true) and not Meta.matches(truck,cls,"owned",{},false,true))
	root.size=Vector2i(1440,900)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await settle(30)
	var economy=game.vehicle_ownership
	var active_id:String=economy.active_id
	for id in ["ford-fiesta","ford-f150","bugatti-chiron","dodge-challenger","audi-rs3","audi-rs6-avante","mazda-rx-8","lamborghini-urus"]:
		economy.owned[id]=true
	economy.player_xp=preload("res://scripts/vehicle/race_progression.gd").player_threshold(20)
	economy.balance=1000000
	var snapshot:Dictionary=economy.owned.duplicate(true)
	var balance:int=economy.balance
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	car.linear_velocity=Vector2.ZERO
	game.ground.living_world.set("seconds",43200.0)
	var markers:Node=game.authored_map_markers
	var dealer_marker:Dictionary={}
	var garage_marker:Dictionary={}
	for marker in markers.markers:
		if str(marker.id)=="marker-starter-dealer":dealer_marker=marker
		if str(marker.id)=="marker-home":garage_marker=marker
	car.global_position=Vector2(dealer_marker.x,dealer_marker.y)*20
	markers.activate()
	await settle(25)
	var dealer:Node=game.dealership_menu
	check("actual_dealer_open_and_original_stock",dealer.overlay.visible and dealer.cards.size()==7,dealer.cards.size())
	var brand_focus:OptionButton=dealer.vehicle_filters.fields.brand
	brand_focus.grab_focus()
	check("filter_keyboard_controller_focus",root.gui_get_focus_owner()==brand_focus and brand_focus.focus_mode==Control.FOCUS_ALL)
	check("each_dealer_card_has_subtle_tag_row",dealer.cards.all(func(item):return item.panel.find_child("VehicleTags",true,false)!=null and item.performance.visible))
	await capture("Streetbound_Dealer_Tags_Filters")
	var bar:Control=dealer.vehicle_filters
	check("dealer_filter_selection_actual_options",select_filter(bar,"brand","Ford") and select_filter(bar,"tag","Hatchback") and select_filter(bar,"drive","FWD"))
	check("dealer_combined_filters_only_two_real_ford_hatches",visible_ids(dealer.cards,"panel").size()==2,visible_ids(dealer.cards,"panel"))
	check("dealer_unowned_filter_keeps_only_focus",select_filter(bar,"availability","Unowned") and visible_ids(dealer.cards,"panel")==["ford-focus"])
	check("dealer_can_buy_filter_matches_live_wallet",select_filter(bar,"availability","Can buy") and visible_ids(dealer.cards,"panel")==["ford-focus"])
	var focus_class:=Meta.stock_class(Catalog.find_by_id("ford-focus"))
	check("dealer_exact_stock_class_and_search",select_filter(bar,"class",focus_class))
	dealer.search.text="FOCUS"
	dealer.search.text_changed.emit(dealer.search.text)
	check("dealer_search_and_all_filters",visible_ids(dealer.cards,"panel")==["ford-focus"])
	root.size=Vector2i(960,600)
	await settle(12)
	check("compact_dealer_filter_toolbar_fits",dealer.vehicle_filters.get_global_rect().end.x<=dealer.overlay.get_global_rect().end.x+1.0)
	await capture("Streetbound_Dealer_Filtered_Compact")
	var buy:Button
	for item in dealer.cards:
		if item.panel.visible:buy=item.action
	check("compact_showroom_real_purchase_button_within_scroll",is_instance_valid(buy) and buy.get_global_rect().end.y<=dealer.scroll.get_global_rect().end.y+1.0)
	root.size=Vector2i(1440,900)
	await settle(10)
	check("dealer_resize_keeps_filtered_spotlight",str(dealer.spotlight.id)=="ford-focus" and visible_ids(dealer.cards,"panel")==["ford-focus"])
	dealer.search.text="zzzz-not-a-car"
	dealer.search.text_changed.emit(dealer.search.text)
	check("dealer_no_match_empty",visible_ids(dealer.cards,"panel").is_empty() and dealer.count_label.text.contains("NO MATCHES"))
	bar.get_node("ClearVehicleFilters").pressed.emit()
	check("dealer_clear_restores_exact_stock",filter_is_clear(bar) and dealer.search.text.is_empty() and visible_ids(dealer.cards,"panel").size()==7)
	dealer.close_menu()
	root.size=Vector2i(1440,900)
	await settle()
	car.global_position=Vector2(garage_marker.x,garage_marker.y)*20
	car.linear_velocity=Vector2.ZERO
	markers.activate()
	await settle(25)
	var garage:Node=game.get_node("VehicleSelector")
	check("actual_owned_garage_open",garage.overlay.visible and garage.cards.size()==snapshot.size(),garage.cards.size())
	check("every_garage_card_tag_and_fitted_class",garage.cards.all(func(item):return item.button.get_node_or_null("VehicleTags")!=null and item.performance.visible and str(item.road_class) in ["E","D","C","B","A","S"]))
	var classes_match:=true
	for item in garage.cards:
		var cfg:=Catalog.make_configuration(item.entry)
		economy.apply_car_upgrades(cfg,str(item.entry.id))
		classes_match=classes_match and str(Parts.rating(cfg)["class"])==str(item.road_class)
	check("garage_filter_classes_match_actual_fitted_game_rating",classes_match)
	await capture("Streetbound_Garage_Tags_Filters")
	bar=garage.vehicle_filters
	var road_class:String=""
	for item in garage.cards:
		if str(item.entry.id)=="ford-f150":road_class=str(item.road_class)
	check("garage_combined_road_class",select_filter(bar,"brand","Ford") and select_filter(bar,"tag","Truck") and select_filter(bar,"class",road_class) and select_filter(bar,"drive","AWD"))
	garage.search.text="f-150"
	garage.search.text_changed.emit(garage.search.text)
	check("garage_exact_owned_truck_identity",visible_ids(garage.cards,"button")==["ford-f150"])
	root.size=Vector2i(960,600)
	await settle(12)
	check("compact_garage_filter_toolbar_fits",garage.vehicle_filters.get_global_rect().end.x<=garage.overlay.get_global_rect().end.x+1.0)
	await capture("Streetbound_Garage_Filtered_Compact")
	root.size=Vector2i(1440,900)
	await settle(10)
	check("garage_resize_keeps_filtered_spotlight",str(garage.spotlight.id)=="ford-f150" and visible_ids(garage.cards,"button")==["ford-f150"])
	garage.search.text="nonexistent"
	garage.search.text_changed.emit(garage.search.text)
	check("garage_empty_state_visible",visible_ids(garage.cards,"button").is_empty() and garage.title_label.text.contains("NO MATCH"))
	bar.get_node("ClearVehicleFilters").pressed.emit()
	check("garage_reset_restores_all_owned",filter_is_clear(bar) and garage.search.text.is_empty() and visible_ids(garage.cards,"button").size()==snapshot.size())
	garage.close_menu()
	root.size=Vector2i(1440,900)
	await settle()
	game.pause_menu.pause_game()
	await settle()
	var dashboard:Node=game.pause_menu.dashboard
	dashboard.show_section("cars")
	await settle()
	bar=dashboard.car_filters
	check("global_car_catalog_preserves_bounded_initial_rows",dashboard.car_filtered.size()==catalog.size() and dashboard.car_rows.size()==18)
	var porsche_class:=Meta.stock_class(Catalog.find_by_id("porsche-911"))
	check("catalog_class_brand_tag_drive_filters",select_filter(bar,"brand","Porsche") and select_filter(bar,"tag","Sports Car") and select_filter(bar,"class",porsche_class) and select_filter(bar,"drive","RWD"))
	dashboard.car_search.text="911"
	dashboard.car_search.text_changed.emit(dashboard.car_search.text)
	check("catalog_filtered_entries_all_match_and_identity_retained",not dashboard.car_filtered.is_empty() and dashboard.car_filtered.all(func(entry):return entry.brand=="Porsche" and "Sports Car" in Meta.tags(entry) and Meta.stock_class(entry)==porsche_class and entry.drivetrain=="RWD" and "911" in entry.display_name))
	check("catalog_rows_have_tags_and_full_stats",dashboard.car_rows.all(func(item):return item.row.get_node_or_null("VehicleTags")!=null and item.row.get_node_or_null("CarRatings")!=null))
	await capture("Streetbound_Catalog_Filters")
	bar.get_node("ClearVehicleFilters").pressed.emit()
	check("catalog_reset_preserves_pagination",dashboard.car_filtered.size()==catalog.size() and dashboard.car_rows.size()==18)
	check("filters_never_buy_or_equip_or_mutate_owned",economy.active_id==active_id and economy.balance==balance and economy.owned==snapshot)
	print("VEHICLE SELECTION FILTERS: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
