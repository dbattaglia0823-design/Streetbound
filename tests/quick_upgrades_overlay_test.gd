extends SceneTree
## Real paused-world upgrade UI, six visible slots and live-part hot swaps.
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress = preload("res://scripts/vehicle/race_progression.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, condition: bool, detail: Variant = "") -> void:
	print("%s %s %s" % ["PASS" if condition else "FAIL",label,str(detail)])
	if not condition:
		failures.append(label)

func tile_bounds(control: Control) -> Rect2:
	return Rect2(control.position,control.size*control.scale)

func _run() -> void:
	var orphans_before:=int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var quick: CanvasLayer = main.quick_upgrades
	var car: VehicleController2D = main.vehicle
	check("quick_overlay_exists_in_playable_scene",quick != null and
		quick.get_script() == load("res://scripts/ui/quick_upgrades_overlay.gd"))
	if quick == null or car == null:
		quit(1)
		return
	check("inventory_construction_does_not_orphan_nodes",int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))==orphans_before)
	check("only_one_fitted_car_panel_exists",quick.picker.get_children().filter(func(child):return child.name=="CurrentFittedCar").size()==1)
	car.set_physics_process(false)
	check("all_regular_and_market_slots_use_one_inventory",quick.inventory_categories.size()==Parts.all_slots().size() and Parts.SLOTS.all(func(slot):return quick.inventory_categories.has(slot)))
	check("obsolete_upgrade_screen_not_instantiated",quick.frame.get_child_count()==2 and quick.frame.find_child("QuickSlot_Engine",true,false)==null and quick.frame.find_child("EquippedCarPreview",true,false)==null and not quick.has_method("_controller_close_picker"))
	check("world_visible_when_closed",
		not quick.overlay.visible and quick.launch_button.visible)
	var test_economy := Ownership.new(false)
	test_economy.car_xp[Ownership.STARTER_ID] = Progress.car_threshold(30)
	test_economy.upgrade_inventory = [
		{"uid":"up-101","template":"engine-street-common"},
		{"uid":"up-102","template":"engine-street-rare"},
		{"uid":"up-103","template":"turbo-balanced-common"},
		{"uid":"up-104","template":"nitrous-sprint-common"},
		{"uid":"up-105","template":"engine-lightweight-common"},
		Parts.make_item("engine-street-common","up-106","overlay-roll-copy")
	]
	quick.economy = test_economy
	# Use a deterministic starter car; no real save is changed.
	var starter := Catalog.find_by_id(Ownership.STARTER_ID)
	Catalog.select(car,starter)
	quick.last_car_id = ""
	quick.refresh()
	car.linear_velocity = Vector2(26,-4)
	var previous_position := car.global_position
	var previous_angle := car.rotation
	var previous_velocity := car.linear_velocity
	var previous_gear := car.transmission.gear
	var previous_rpm := car.transmission.rpm
	var before_power := car.config.engine_power_kw
	quick.open_menu()
	check("quick_overlay_pauses_world_anywhere",
		paused and quick.overlay.visible and not quick.launch_button.visible)
	quick._open_slot("engine")
	# Godot lays out newly inserted controls on the following idle frame.
	await process_frame
	await process_frame
	check("current_stats_visible_in_inventory",quick.current_car_panel.is_visible_in_tree() and quick.current_performance.is_visible_in_tree())
	check("picker_uses_three_column_inventory_grid",quick.picker_parts is GridContainer and quick.picker_parts.columns == 3)
	check("inventory_uses_three_panel_full_screen",quick.picker.position==Vector2.ZERO and quick.inventory_categories.size()==Parts.all_slots().size() and quick.comparison_panel.position.x>quick.picker_parts.get_parent().position.x)
	check("inventory_defaults_to_individual_owned_copies",not quick.show_catalog and quick.picker_parts.get_child_count()==4 and quick.picker_parts.has_node("Part_up_101") and quick.picker_parts.has_node("Part_up_106"))
	for slot in Parts.SLOTS:
		var art_path := "res://assets/ui/inventory/"+str(slot)+".webp"
		check("inventory_art_imports_"+str(slot),ResourceLoader.exists(art_path,"Texture2D") and load(art_path) is Texture2D)
	quick.rarity_filter.select(3)
	quick._filter_rarity(3)
	check("inventory_rare_filter_shows_only_rare_copy",quick.picker_parts.get_child_count()==1 and quick.picker_parts.has_node("Part_up_102"))
	quick.rarity_filter.select(0)
	quick._filter_rarity(0)
	quick._toggle_catalog()
	await process_frame
	await process_frame
	var preview_before := car.config.engine_power_kw
	var preview_inventory := test_economy.upgrade_inventory.duplicate(true)
	quick._show_comparison(preload("res://scripts/vehicle/upgrade_parts.gd").get_part("engine-high-rpm-legendary"))
	check("comparison_is_visible_and_uses_four_dyno_curves",quick.comparison_panel.is_visible_in_tree() and quick.comparison_graphs.size()==4 and quick.comparison_graphs.all(func(line):return line.points.size()==32))
	check("comparison_preview_does_not_equip_or_modify_vehicle",is_equal_approx(car.config.engine_power_kw,preview_before) and test_economy.upgrade_inventory==preview_inventory and test_economy.equipped_uid(Ownership.STARTER_ID,"engine").is_empty())
	var owned_buttons := 0
	var all_tiles_fit_and_illustrated := true
	var unowned_buttons := 0
	var all_unowned_disabled := true
	for button in quick.picker_parts.get_children():
		var art := button.get_node_or_null("PartIcon") as TextureRect
		var title:=button.get_node_or_null("PartName") as Label
		var state:=button.get_node_or_null("PartState") as Label
		var valid: bool=button.custom_minimum_size.x>button.custom_minimum_size.y and art!=null and art.texture!=null and art.size.x>=70.0 and title!=null and state!=null
		if valid:
			var bounds := Rect2(Vector2.ZERO,button.custom_minimum_size)
			var art_rect := tile_bounds(art)
			var title_rect := tile_bounds(title)
			var footer_rect := tile_bounds(state)
			valid = bounds.grow(.01).encloses(art_rect) and title_rect.end.y<=art_rect.position.y+.01 and art_rect.end.y<=footer_rect.position.y+.01
			var occupied: Array[Rect2] = [art_rect]
			for child in button.get_children():
				if not child is Label:
					continue
				var label := child as Label
				var rect := tile_bounds(label)
				var slot: Rect2 = label.get_meta("tile_text_slot",Rect2())
				var minimum := label.get_combined_minimum_size()
				var fits := rect.size.x>0.0 and rect.size.y>0.0 and bounds.grow(.01).encloses(rect) and slot.grow(.01).encloses(rect)
				fits = fits and label.scale.x>0.0 and label.scale.y>0.0 and label.scale.x<=1.0 and label.scale.y<=1.0
				fits = fits and label.size.x+.01>=minimum.x and label.size.y+.01>=minimum.y
				if label.autowrap_mode==TextServer.AUTOWRAP_OFF:
					var measured := label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size"))
					fits = fits and measured.x*label.scale.x<=rect.size.x+.01 and measured.y*label.scale.y<=rect.size.y+.01
				for previous in occupied:
					if previous.grow(-.02).intersects(rect.grow(-.02)):
						fits=false
				occupied.append(rect)
				if not fits:
					print("PART LABEL GEOMETRY ",button.name,"/",label.name," text=",label.text," slot=",slot," bounds=",rect," min=",minimum," scale=",label.scale)
				valid = valid and fits
		if not valid:
			print("PART TILE GEOMETRY ",button.name," tile=",button.size," art=",art.get_rect() if art!=null else Rect2()," title=",tile_bounds(title) if title!=null else Rect2()," footer=",tile_bounds(state) if state!=null else Rect2())
		all_tiles_fit_and_illustrated = all_tiles_fit_and_illustrated and valid
		if button.name.begins_with("Part_"):
			owned_buttons += 1
		elif button.name.begins_with("Unowned_"):
			unowned_buttons += 1
			all_unowned_disabled = all_unowned_disabled and button.disabled
	check("all_part_tiles_have_large_art_and_in_frame_text",all_tiles_fit_and_illustrated)
	check("catalog_lists_all_20_templates_and_individual_owned_copies",
		quick.picker.visible and quick.show_catalog and quick.picker_parts.get_child_count() == 21 and
		owned_buttons == 4 and unowned_buttons == 17 and all_unowned_disabled)
	quick._toggle_catalog()
	quick.inventory_search.text="Lightweight"
	quick._search_inventory("Lightweight")
	check("search_filters_owned_names",quick.picker_parts.get_child_count()==1 and quick.picker_parts.has_node("Part_up_105"))
	quick.inventory_search.text=""
	quick._search_inventory("")
	quick._show_comparison(Parts.resolve_item(test_economy.get_upgrade_item("up-101")))
	check("selecting_part_does_not_equip",test_economy.equipped_uid(Ownership.STARTER_ID,"engine").is_empty() and not quick.inventory_equip.disabled)
	quick._equip_preview()
	check("first_part_installs_from_overlay",
		test_economy.equipped_uid(Ownership.STARTER_ID,"engine") == "up-101" and
		car.config.engine_power_kw > before_power)
	var live_physical:Label=quick.current_performance.find_child("PhysicalNumbers",true,false)
	check("visible_current_specs_refresh_after_actual_install",live_physical.is_visible_in_tree() and live_physical.text==Stats.numbers(Stats.measure(car.config)).replace("\n","    •    "))
	var first_power := car.config.engine_power_kw
	quick._install_uid("up-102")
	check("hot_swap_replaces_same_slot_not_stack",
		test_economy.equipped_uid(Ownership.STARTER_ID,"engine") == "up-102" and
		car.config.engine_power_kw > first_power and
		test_economy.installed_templates(Ownership.STARTER_ID).size() == 1)
	quick._unequip_selected()
	check("unequip_returns_to_stock_without_drift",
		test_economy.equipped_uid(Ownership.STARTER_ID,"engine") == "" and
		is_equal_approx(car.config.engine_power_kw,before_power),
		[before_power,car.config.engine_power_kw])
	# Lightweight Engine proves the new mass stat reaches live car physics.
	quick._open_slot("engine")
	var stock_mass := car.config.mass_kg
	quick._install_uid("up-105")
	check("lightweight_engine_hot_swap_reduces_actual_vehicle_mass",
		car.config.mass_kg < stock_mass and
		test_economy.equipped_uid(Ownership.STARTER_ID,"engine") == "up-105")
	quick._unequip_selected()
	check("lightweight_engine_unequip_restores_stock_mass",
		is_equal_approx(car.config.mass_kg,stock_mass))
	# Turbo kits must work on stock naturally aspirated cars. Swapping the
	# whole slot in-game must affect boost physics and restore the stock voice.
	quick._open_slot("turbo")
	var stock_boost := car.config.boost_max_psi
	var stock_induction := car.config.audio_induction
	quick._install_uid("up-103")
	check("turbo_hot_swap_creates_real_manifold_boost",
		car.config.boost_max_psi > stock_boost and
		test_economy.equipped_uid(Ownership.STARTER_ID,"turbo") == "up-103")
	if stock_induction == "naturally_aspirated":
		check("turbo_hot_swap_activates_turbo_audio",car.config.audio_induction=="turbo")
	quick._unequip_selected()
	check("removing_turbo_restores_stock_boost_and_audio",
		is_equal_approx(car.config.boost_max_psi,stock_boost) and
		car.config.audio_induction == stock_induction)
	# The new Nitrous slot is not just decorative. It changes live tank size
	# and enables temporary torque without spawning a new car.
	quick._open_slot("nitrous")
	quick._install_uid("up-104")
	check("nitrous_inventory_shows_only_owned_copy",
		quick.picker_parts.get_child_count()==1 and quick.picker_parts.has_node("Part_up_104"))
	quick._toggle_catalog()
	check("nitrous_catalog_shows_all_future_reward_variants",
		quick.picker_parts.get_child_count()==20)
	quick._toggle_catalog()
	check("nitrous_slot_installs_real_tank",
		car.config.nitrous_capacity_seconds > 1.0 and
		car.config.nitrous_torque_fraction > 0.0 and
		car.nitrous_fuel_seconds > 0.0)
	var original_tank: float = car.nitrous_fuel_seconds
	car.nitrous_fuel_seconds = original_tank * 0.45
	quick._unequip_selected()
	quick._install_uid("up-104")
	check("nitrous_unequip_reinstall_does_not_refill_tank",
		car.nitrous_fuel_seconds <= original_tank * 0.46)
	quick._unequip_selected()
	check("nitrous_removal_disables_burn",
		is_equal_approx(car.config.nitrous_torque_fraction,0.0) and
		is_equal_approx(car.config.nitrous_capacity_seconds,0.0))
	check("swap_preserves_car_position_speed_and_transmission",
		car.global_position.is_equal_approx(previous_position) and
		car.rotation == previous_angle and
		car.linear_velocity == previous_velocity and
		car.transmission.gear == previous_gear and
		car.transmission.rpm == previous_rpm)
	# Presets/Inbox Back returns to the same inventory screen; no legacy view.
	quick._open_locker()
	check("presets_inbox_visible",quick.locker.visible)
	var back:=InputEventJoypadButton.new()
	back.button_index=JOY_BUTTON_B;back.pressed=true
	root.push_input(back)
	back.pressed=false;root.push_input(back)
	await process_frame
	check("controller_back_from_presets_keeps_inventory",quick.overlay.visible and quick.picker.is_visible_in_tree() and not quick.locker.visible)
	back.pressed=true;root.push_input(back)
	back.pressed=false;root.push_input(back)
	await process_frame
	check("controller_back_closes_inventory_not_legacy",not quick.overlay.visible and not paused)
	quick.open_menu()
	var upgrade_key:=InputEventAction.new()
	upgrade_key.action="upgrades";upgrade_key.pressed=true
	root.push_input(upgrade_key)
	upgrade_key.pressed=false;root.push_input(upgrade_key)
	await process_frame
	check("upgrade_toggle_closes_inventory_not_legacy",not quick.overlay.visible and not paused)
	quick.open_menu()
	quick._open_locker()
	var esc:=InputEventKey.new()
	esc.keycode=KEY_ESCAPE;esc.physical_keycode=KEY_ESCAPE;esc.pressed=true
	root.push_input(esc)
	esc.pressed=false;root.push_input(esc)
	await process_frame
	check("keyboard_escape_from_presets_returns_inventory",quick.overlay.visible and not quick.locker.visible)
	esc.pressed=true;root.push_input(esc)
	esc.pressed=false;root.push_input(esc)
	await process_frame
	check("keyboard_escape_from_inventory_closes",not quick.overlay.visible and not paused)
	quick.open_menu()
	quick.close_menu()
	check("close_resumes_existing_game",
		not paused and not quick.overlay.visible and quick.launch_button.visible)
	paused = true
	quick.open_menu()
	check("cannot_override_other_paused_menu",
		not quick.overlay.visible and paused)
	paused = false
	main.queue_free()
	print("QUICK UPGRADES OVERLAY: ",
		"PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
