extends SceneTree
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Metadata=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Dealer=preload("res://scripts/world/dealership_config.gd")
var failed:Array[String]=[]
var output:=""
func _initialize()->void:call_deferred("run")
func check(name:String,ok:bool,details:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,details])
	if not ok:failed.append(name)
	return ok
func settle(n:=8)->void:
	for i in n:await process_frame
func capture(name:String)->void:
	if output.is_empty() or DisplayServer.get_name()=="headless":return
	await settle(24);await RenderingServer.frame_post_draw
	check("rendered_"+name,root.get_texture().get_image().save_png(output.path_join(name+".png"))==OK,root.size)
func press_key(code:int)->void:
	var e:=InputEventKey.new();e.keycode=code;e.physical_keycode=code;e.pressed=true;root.push_input(e);e.pressed=false;root.push_input(e)
func press_pad(button:int)->void:
	var e:=InputEventJoypadButton.new();e.button_index=button;e.pressed=true;root.push_input(e);e.pressed=false;root.push_input(e)
func back_pad()->void:press_pad(JOY_BUTTON_B)
func find_card(cards:Array,id:String)->Dictionary:
	for card in cards:
		if str(card.entry.id)==id:return card
	return {}
func search(finder:Node,query:String)->void:
	finder.search.text=query;finder.search.text_changed.emit(query)
func filter(finder:Node,key:String,value:String)->bool:
	var field:OptionButton=finder.filters.fields[key]
	for i in field.item_count:
		if str(field.get_item_metadata(i))==value:
			field.select(i);field.item_selected.emit(i);return true
	return false
func clear_filters(finder:Node)->void:
	finder.filters.find_child("ClearVehicleFilters",true,false).pressed.emit()
func park(car:VehicleController2D,p:Vector2)->void:
	Grid.teleport(car,Grid.pose(p,Vector2.RIGHT));car.linear_velocity=Vector2.ZERO
	car.velocity=Vector2.ZERO
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):printerr("FAIL isolated profile");quit(1);return
	output=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	root.size=Vector2i(1440,900);await settle()
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await settle(30)
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var wallet:Ownership=game.vehicle_ownership
	var selector:Node=game.get_node("VehicleSelector")
	var menu:Node=game.pause_menu
	var dash:Node=menu.dashboard
	var marker_source:Node=game.authored_map_markers
	# Real canonical settlements seed only the isolated profile.
	for i in 20:wallet.record_completed_race("cars-qa-"+str(i),12.0)
	var owned_ids:Array[String]=[]
	var choices:Array=Catalog.all().duplicate()
	choices.sort_custom(func(a,b):return int(a.price_usd)<int(b.price_usd))
	for entry in choices:
		if not wallet.owns(str(entry.id)) and wallet.can_buy_at_level(entry) and wallet.can_afford(entry):
			if wallet.purchase(str(entry.id))=="purchased":owned_ids.append(str(entry.id))
			if owned_ids.size()==2:break
	if not check("seeded_real_owned_collection",owned_ids.size()==2 and wallet.owned_count()==3,[owned_ids,wallet.balance]):quit(1);return
	var initial_id:=wallet.active_id
	var initial_config:=car.config
	var target:Dictionary={}
	var dealer:Dictionary={}
	for marker in marker_source.markers:
		if str(marker.type)!="dealership" or not marker_source._enabled(marker):continue
		for id in marker.get("properties",{}).get("dealer_inventory",[]):
			var entry:Dictionary=Catalog.find_by_id(str(id))
			if not entry.is_empty() and not wallet.owns(str(id)) and wallet.can_buy_at_level(entry) and wallet.can_afford(entry):
				target=entry;dealer=marker;break
		if not target.is_empty():break
	if not check("actual_manual_dealer_stock_target",not target.is_empty(),[target.get("id"),dealer.get("name")]):quit(1);return
	# Normal pause outside garage: browse only.
	park(car,Vector2(245,584));game.ground.stream_at(car.global_position)
	menu.pause_game();await settle()
	if not check("normal_pause_has_one_cars_entry",dash.nav_buttons.cars.visible and dash.nav_buttons.cars.text=="CARS" and not dash.nav_buttons.has("collection")):quit(1);return
	dash.nav_buttons.cars.pressed.emit();await settle(15)
	if not check("pause_car_entry_defaults_to_owned",selector.overlay.visible and selector.current_tab=="owned" and selector.browse_only and selector.close_button.text.begins_with("RETURN TO PAUSE")):quit(1);return
	check("owned_page_only_own_cars",selector.cards.size()==wallet.owned_count() and selector.cards.all(func(item):return wallet.owns(str(item.entry.id))))
	check("cars_modal_above_transient_driving_loot",selector.layer>game.quick_upgrades.layer and wallet.owned_count()==3)
	await capture("Cars_Owned_1440")
	var other:=find_card(selector.cards,owned_ids[0])
	other.button.pressed.emit();await settle()
	check("normal_pause_cannot_equip_remotely",wallet.active_id==initial_id and car.config==initial_config and selector.overlay.visible)
	selector.find_tab_button.grab_focus();press_key(KEY_ENTER);await settle(15)
	if not check("actual_find_tab_all_catalogue",selector.current_tab=="find" and selector.finder_slot.visible and not selector.owned_body.visible and selector.finder.filtered.size()==Catalog.all().size()):quit(1);return
	check("keyboard_enter_activates_find_tab",selector.find_tab_button.has_focus())
	var finder:Node=selector.finder
	var sorted:=true
	for i in range(1,finder.filtered.size()):sorted=sorted and int(finder.filtered[i-1].price_usd)<=int(finder.filtered[i].price_usd)
	check("finder_price_sort_and_batch",sorted and finder.rows.size()==18)
	check("finder_1440_columns",finder.grid.columns==3,[finder.grid.columns,finder.scroller.size,root.size,root.get_visible_rect()])
	check("finder_1440_equal_card_width",absf(finder.rows[0].row.size.x-finder.rows[1].row.size.x)<=1.0)
	check("finder_1440_card_content_fits",finder.rows.slice(0,3).all(func(i):return i.row.get_combined_minimum_size().x<=i.row.size.x and i.row.get_global_rect().end.x<=finder.scroller.get_global_rect().end.x))
	await capture("Cars_Find_1440")
	root.size=Vector2i(960,600);await settle(20)
	check("finder_top_tabs_fit_compact",selector.owned_tab_button.get_global_rect().end.x<=root.get_visible_rect().end.x+1 and selector.find_tab_button.get_global_rect().end.x<=root.get_visible_rect().end.x+1)
	check("finder_960_columns",finder.grid.columns==3,[finder.grid.columns,finder.scroller.size,root.size,root.get_visible_rect()])
	check("finder_960_equal_card_width",absf(finder.rows[0].row.size.x-finder.rows[1].row.size.x)<=1.0)
	check("finder_960_card_content_fits",finder.rows.slice(0,3).all(func(i):return i.row.get_combined_minimum_size().x<=i.row.size.x and i.row.get_global_rect().end.x<=finder.scroller.get_global_rect().end.x))
	await capture("Cars_Find_960")
	# Real arrow navigation stays in the same physical card row.
	finder.rows[0].row.grab_focus();press_key(KEY_RIGHT);await settle()
	check("finder_right_focus_next_card",finder.rows[1].row.has_focus())
	press_key(KEY_DOWN);await settle()
	check("finder_down_focus_next_row",finder.rows[4].row.has_focus())
	press_pad(JOY_BUTTON_DPAD_RIGHT);await settle()
	check("finder_dpad_right_focus_next_card",finder.rows[5].row.has_focus())
	check("finder_initial_visible_preview_budget",finder.rows.size()==18 and finder.rows.filter(func(i):return i.photo.texture!=null).size()<=12)

	root.size=Vector2i(680,600);await settle(20)
	check("finder_2_columns",finder.grid.columns==2,[finder.grid.columns,finder.scroller.size,root.size,root.get_visible_rect()])
	check("finder_2_equal_card_width",absf(finder.rows[0].row.size.x-finder.rows[1].row.size.x)<=1.0)
	check("finder_2_card_content_fits",finder.rows.slice(0,2).all(func(i):return i.row.get_combined_minimum_size().x<=i.row.size.x and i.row.get_global_rect().end.x<=finder.scroller.get_global_rect().end.x))
	check("finder_2_compensates_narrow_card_font",finder.rows[0].row.find_child("CarName",true,false).get_theme_font_size("font_size")>18)
	await capture("Cars_Find_680")
	root.size=Vector2i(460,600);await settle(20)
	check("finder_1_columns",finder.grid.columns==1,[finder.grid.columns,finder.scroller.size,root.size,root.get_visible_rect()])
	check("finder_1_equal_card_width",absf(finder.rows[0].row.size.x-finder.rows[1].row.size.x)<=1.0)
	check("finder_1_card_content_fits",finder.rows.slice(0,1).all(func(i):return i.row.get_combined_minimum_size().x<=i.row.size.x and i.row.get_global_rect().end.x<=finder.scroller.get_global_rect().end.x))
	check("finder_1_compensates_narrow_card_font",finder.rows[0].row.find_child("CarName",true,false).get_theme_font_size("font_size")>=32)
	await capture("Cars_Find_460")
	root.size=Vector2i(960,600);await settle(20)
	finder.scroller.scroll_vertical=int(finder.scroller.get_v_scroll_bar().max_value);await settle(12)
	check("finder_resized_back_to_normal",finder.grid.columns==3 and finder.rows[0].row.find_child("CarName",true,false).get_theme_font_size("font_size")==18)
	check("finder_scroll_lazy_loads_next_batch",finder.rows.size()>18 and finder.rows.size()<=36,finder.rows.size())

	search(finder,"qa-no-match-xyz");await settle()
	check("search_empty_state",finder.filtered.is_empty() and finder.empty.visible)
	clear_filters(finder);await settle()
	check("clear_restores_live_catalogue",finder.filtered.size()==Catalog.all().size())
	var wanted_class:=Metadata.stock_class(target)
	check("class_filter_selected",filter(finder,"class",wanted_class));await settle()
	check("actual_class_filter",finder.filtered.size()>0 and finder.filtered.all(func(e):return Metadata.stock_class(e)==wanted_class))
	clear_filters(finder);await settle()
	var tag:String=str(Metadata.tags(target)[0])
	check("tag_filter_selected",filter(finder,"tag",tag));await settle()
	check("actual_tag_filter",finder.filtered.size()>0 and finder.filtered.all(func(e):return tag in Metadata.tags(e)))
	clear_filters(finder);await settle()
	check("ownership_filter_selected",filter(finder,"availability","Owned"));await settle()
	check("finder_owned_filter",finder.filtered.size()==wallet.owned_count() and finder.filtered.all(func(e):return wallet.owns(str(e.id))))
	clear_filters(finder);await settle()
	selector.owned_tab_button.pressed.emit();await settle()
	check("owned_tab_switch_preserves_collection",selector.current_tab=="owned" and selector.cards.size()==wallet.owned_count())
	await capture("Cars_Owned_960")
	selector.find_tab_button.pressed.emit();await settle(10)
	search(finder,str(target.display_name));await settle(12)
	var found:=find_card(finder.rows,str(target.id))
	if not check("real_target_visible_and_stock_route_enabled",not found.is_empty() and not found.row.disabled,found.get("site",{})):quit(1);return
	check("finder_sparse_result_stays_single_card_width",found.row.size.x<finder.scroller.size.x*0.5,[found.row.size,finder.scroller.size])
	var site:Dictionary=found.site
	var pre_balance:=wallet.balance
	found.row.pressed.emit();await settle(15)
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var waypoints:Node=hud.waypoints
	if not check("finder_routes_to_actual_stocked_dealer_not_purchase",waypoints.active and not selector.overlay.visible and wallet.balance==pre_balance and wallet.active_id==initial_id and str(waypoints.destination_name)==str(site.get("name")),[waypoints.destination_name,waypoints.destination_m,site]):quit(1);return
	var routed:Dictionary={}
	for marker in marker_source.markers:
		if str(marker.type)=="dealership" and str(marker.name)==str(waypoints.destination_name) and str(target.id) in marker.properties.get("dealer_inventory",[]):
			routed=marker;break
	if not check("gps_target_matches_actual_manual_stock",not routed.is_empty() and Rules.contains_interaction(routed,waypoints.destination_m),routed.get("name","")):quit(1);return
	menu.resume_game();await settle()
	park(car,Vector2(float(routed.x),float(routed.y)));game.ground.stream_at(car.global_position)
	game.living_world.seconds=43200.0;game.living_world._refresh()
	await settle(8)
	marker_source.activate();await settle(15)
	var showroom:Node=game.dealership_menu
	if not check("actual_routed_dealer_opens_with_authored_stock",showroom.overlay.visible and Dealer.sells(showroom._active_shop,str(target.id)),showroom._active_shop.get("name","")):quit(1);return
	var purchase:=find_card(showroom.cards,str(target.id))
	if not check("actual_dealer_purchase_card_available",not purchase.is_empty() and not purchase.action.disabled):quit(1);return
	purchase.action.pressed.emit();await settle(10)
	check("confirmed_actual_purchase_only_at_dealer",wallet.owns(str(target.id)) and wallet.balance==pre_balance-int(target.price_usd) and wallet.active_id==initial_id)
	showroom.close_menu();await settle()
	var garage:Dictionary={}
	for marker in marker_source.markers:
		if str(marker.type)=="garage" and marker_source.travel_entitled(marker,false):
			var pose:Dictionary=marker_source.travel_pose(str(marker.id),car)
			if not pose.is_empty():Grid.teleport(car,pose);garage=marker;break
	if not check("actual_garage_parking",not garage.is_empty()):quit(1);return
	car.linear_velocity=Vector2.ZERO;game.ground.stream_at(car.global_position)
	menu.open_garage();await settle(15)
	if not check("garage_single_cars_navigation",menu.menu_state=="garage" and car.garage_ghost and dash.nav_buttons.cars.visible and not dash.nav_buttons.has("collection")):quit(1);return
	dash.nav_buttons.cars.pressed.emit();await settle(15)
	check("garage_default_owned_and_contextual_return",selector.overlay.visible and selector.current_tab=="owned" and not selector.browse_only and selector.close_button.text.begins_with("RETURN TO GARAGE"))
	await capture("Cars_Garage_Owned_960")
	var purchased:=find_card(selector.cards,str(target.id))
	if not check("newly_purchased_owned_card_visible",not purchased.is_empty()):quit(1);return
	purchased.button.pressed.emit();await settle(15)
	check("equip_in_actual_garage_and_persistent_wallet",wallet.active_id==str(target.id) and car.config.audio_sample_id==str(target.id) and menu.menu_state=="garage" and not selector.overlay.visible and Ownership.new().active_id==str(target.id))
	dash.nav_buttons.cars.pressed.emit();await settle();selector.find_tab_button.pressed.emit();await settle();press_key(KEY_ESCAPE);await settle(12)
	check("escape_from_find_returns_garage",menu.menu_state=="garage" and not selector.overlay.visible)
	dash.nav_buttons.cars.pressed.emit();await settle();check("reopen_defaults_owned",selector.current_tab=="owned")
	back_pad();await settle(12)
	check("controller_back_returns_garage",menu.menu_state=="garage" and not selector.overlay.visible)
	menu.resume_game();await settle()
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	selector.open_menu();await settle()
	if selector.overlay.visible:
		check("direct_garage_selection_returns_driving",selector.current_tab=="owned" and selector.close_button.text.begins_with("RETURN TO DRIVING"))
		selector.close_button.pressed.emit();await settle()
	else:check("direct_garage_selection_opens",false)
	check("return_to_driving_unpaused",menu.menu_state.is_empty() and not paused and not selector.overlay.visible and selector.layer==16)
	# Real debug Test Drive entry (same packaged map, no user draft) allows
	# unrestricted selection and preserves isolation from normal save.
	game.queue_free();await settle(20)
	set_meta("streetbound_editor_test_drive",true)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await settle(25)
	selector=game.get_node("VehicleSelector");car=game.vehicle;car.set_physics_process(false)
	park(car,Vector2(245,584));selector.open_menu();await settle(15)
	check("actual_test_drive_unrestricted_cars",game.map_test_drive and not game.vehicle_ownership.persist_enabled and selector.overlay.visible and selector.current_tab=="owned" and not selector.browse_only and selector.close_button.text.begins_with("RETURN TO DRIVING"))
	selector.find_tab_button.pressed.emit();await settle()
	check("test_drive_find_tab",selector.current_tab=="find" and selector.finder.filtered.size()==Catalog.all().size())
	selector.close_button.pressed.emit();await settle()
	check("test_drive_return_driving",not paused and not selector.overlay.visible)
	print("ACTUAL CARS QA: ","PASS" if failed.is_empty() else str(failed))
	quit(0 if failed.is_empty() else 1)
