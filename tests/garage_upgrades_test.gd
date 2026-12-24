extends SceneTree
## Upgrade inventory, race drops, gated car-specific slots, real physics
## specialization and saved/restored garage loadouts.
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress = preload("res://scripts/vehicle/race_progression.gd")
const GarageGeometry = preload("res://scripts/world/garage_geometry.gd")
const PPM := 20.0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passed else "FAIL",name,detail])
	if not passed:
		failures.append(name)


func check_rolled_inventory() -> void:
	var id := "engine-street-common"
	var base := Parts.get_part(id)
	var old := Parts.resolve_item({"uid":"up-1","template":id})
	check("legacy_roll_remains_fixed",old.modifiers == base.modifiers)
	var item := Parts.make_item(id,"up-2","test-run-0001")
	var rolled := Parts.resolve_item(item)
	check("seed_round_trip_reproduces_roll",rolled == Parts.resolve_item(Parts.normalize_item(item)))
	var bounded := true
	for key in base.modifiers:
		var v := float(base.modifiers[key])
		bounded = bounded and float(rolled.modifiers[key]) >= minf(v*0.8,v*1.2)-0.000001 and float(rolled.modifiers[key]) <= maxf(v*0.8,v*1.2)+0.000001
	check("rolled_stats_stay_in_bounds",bounded and rolled.modifiers != base.modifiers)
	var second := Parts.make_item(id,"up-3","test-run-0002")
	check("duplicate_rolls_vary",Parts.resolve_item(second).modifiers != rolled.modifiers)
	check("invalid_seed_falls_back",Parts.resolve_item({"uid":"up-2","template":id,"roll_seed":-1,"roll_version":1}).modifiers == base.modifiers)
	var loot := Ownership.new(false)
	loot.upgrade_inventory.append(item)
	loot.upgrade_inventory.append(second)
	loot.car_xp[loot.active_id] = Progress.car_threshold(10)
	check("rolled_copy_installs",loot.install_part(loot.active_id,"up-2")=="installed")
	check("equipped_stats_use_individual_roll",loot.installed_templates(loot.active_id)[0].modifiers == rolled.modifiers)
	check("lock_specific_spare",loot.set_part_locked("up-3",true)=="locked")
	check("locked_spare_cannot_sell",loot.duplicate_sale_price("up-3")==0 and loot.sell_duplicate_part("up-3")=="not_sellable")
	check("lock_survives_normalization",bool(Parts.normalize_item(loot.get_upgrade_item("up-3")).get("locked",false)))
	check("unlocked_spare_can_sell",loot.set_part_locked("up-3",false)=="unlocked" and loot.duplicate_sale_price("up-3")>0)


func run() -> void:
	check_rolled_inventory()
	# Developer Mode must use the real catalogs and must never save its grants.
	var had_career:=FileAccess.file_exists(Ownership.SAVE_PATH)
	var career_hash:=FileAccess.get_sha256(Ownership.SAVE_PATH) if had_career else ""
	var sandbox:=Ownership.new(false)
	check("developer_mode_off_by_default",not sandbox.developer_mode and sandbox.owned_count()==1)
	check("developer_mode_refused_for_online",not sandbox.enter_developer_mode(true) and sandbox.owned_count()==1 and not sandbox.developer_mode)
	check("developer_mode_grants_cash_and_all_catalog_cars",sandbox.enter_developer_mode() and sandbox.balance==Ownership.DEVELOPER_CASH and sandbox.owned_count()==Catalog.all().size())
	var all_maxed:=sandbox.player_level()==Progress.MAX_PLAYER_LEVEL
	for car in Catalog.all():
		all_maxed=all_maxed and sandbox.level_for_car(str(car.id))==Progress.MAX_CAR_LEVEL
	check("developer_mode_all_levels_unlocked",all_maxed)
	var all_parts:=true
	var granted: Dictionary={}
	for item in sandbox.upgrade_inventory:
		granted[str(item.template)]=int(granted.get(str(item.template),0))+1
		all_parts=all_parts and sandbox.can_install_part(Ownership.STARTER_ID,str(item.uid))=="ready"
	check("developer_mode_all_regular_and_black_market_parts_installable",all_parts and granted.size()==Parts.all().size()+Parts.BLACK_MARKET.size() and granted.values().all(func(n):return n==Ownership.DEVELOPER_PART_COPIES))
	var granted_count:=sandbox.upgrade_inventory.size()
	check("developer_mode_grants_are_idempotent",sandbox.enter_developer_mode() and sandbox.upgrade_inventory.size()==granted_count)
	# Even an accidental persistence flag change cannot export sandbox progress.
	sandbox.persist_enabled=true
	check("developer_mode_save_is_isolated",sandbox.save() and FileAccess.file_exists(Ownership.SAVE_PATH)==had_career and (not had_career or FileAccess.get_sha256(Ownership.SAVE_PATH)==career_hash))
	var normal:=Ownership.new(false)
	check("normal_career_stays_unmodified",not normal.developer_mode and normal.balance==Ownership.STARTING_CASH and normal.owned_count()==1 and normal.upgrade_inventory.is_empty())
	check("only_six_current_upgrade_types",Parts.SLOTS.size() == 6)
	check("all_155_part_variants_loaded",Parts.all().size() == 155)
	var complete := true
	for slot in Parts.SLOTS:
		for rarity in Parts.RARITIES:
			var variants := 0
			for part in Parts.in_slot(slot):
				if str(part.rarity) == rarity:
					variants += 1
			complete = complete and variants == (7 if slot in ["tires","suspension"] else 5 if slot=="turbo" else 4)
	check("each_part_type_has_expected_variants_per_rarity",complete)
	var market := Ownership.new(false)
	market.balance=200000
	check("black_market_is_purchase_only",Parts.BLACK_MARKET.size()==8 and Parts.all().size()==155 and Parts.get_part("bm-chassis-reinforced").get("race_drop_enabled")==false)
	check("market_reputation_gate",market.purchase_black_market("bm-chassis-reinforced")=="rep_locked")
	market.underground_reputation=60
	check("advanced_market_gate",market.purchase_black_market("bm-chassis-heavy")=="rep_locked")
	check("market_purchase_uses_canonical_cash_and_uid",market.purchase_black_market("bm-chassis-reinforced")=="purchased" and market.balance==182000 and market.upgrade_inventory.size()==1)
	var market_uid := str(market.upgrade_inventory[0].uid)
	check("market_install_uses_rep_not_car_xp",market.install_part(Ownership.STARTER_ID,market_uid)=="installed")
	var stock_market := Catalog.make_configuration(Catalog.find_by_id(Ownership.STARTER_ID))
	var upgraded_market := Catalog.make_configuration(Catalog.find_by_id(Ownership.STARTER_ID))
	market.apply_car_upgrades(upgraded_market,Ownership.STARTER_ID)
	check("market_armor_changes_real_health_and_mass",upgraded_market.max_health_points==roundi(stock_market.max_health_points*1.25) and upgraded_market.mass_kg>stock_market.mass_kg)
	check("market_bumper_purchase",market.purchase_black_market("bm-bumper-reinforced")=="purchased" and market.install_part(Ownership.STARTER_ID,str(market.upgrade_inventory[1].uid))=="installed")
	var protected_market := Catalog.make_configuration(Catalog.find_by_id(Ownership.STARTER_ID))
	market.apply_car_upgrades(protected_market,Ownership.STARTER_ID)
	check("market_slots_stack_without_replacing_race_slots",market.installed_templates(Ownership.STARTER_ID).size()==2 and is_equal_approx(protected_market.impact_damage_factor,0.85))
	check("market_unequip_restores_baseline",market.unequip_part(Ownership.STARTER_ID,"chassis")=="removed")
	market.balance=0
	check("market_insufficient_funds_no_new_item",market.purchase_black_market("bm-cargo-light")=="insufficient_funds" and market.upgrade_inventory.size()==2)
	var damage_script := preload("res://scripts/vehicle/vehicle_damage.gd")
	var baseline_damage = damage_script.new()
	var market_damage = damage_script.new()
	check("bumper_reduces_actual_impact_damage",market_damage.register_impact(20.0,1.0,protected_market.impact_damage_factor)<baseline_damage.register_impact(20.0,1.0))
	market_damage.integrity=10.0
	check("engine_shield_reduces_critical_loss",market_damage.drive_fraction(0.5)>market_damage.drive_fraction())
	market_damage.integrity=0.0
	check("engine_shield_cannot_move_destroyed_vehicle",market_damage.drive_fraction(0.5)==0.0)
	var economy := Ownership.new(false)
	check("fresh_ownership_has_no_upgrade_loot",
		economy.upgrade_inventory.is_empty() and economy.upgrade_loadouts.is_empty())
	check("invalid_race_never_creates_part",
		str(economy.record_completed_race("bad",0.0).result) != "completed" and \
		economy.upgrade_inventory.is_empty())
	var result := economy.record_completed_race("upgrade-test-first-race",12.5)
	check("winning_race_always_awards_owned_part",
		str(result.get("result","")) == "completed" and \
		result.get("part",{}) is Dictionary and \
		not (result.get("part",{}) as Dictionary).is_empty() and \
		economy.upgrade_inventory.size() == 1)
	var awarded_uid := str(result.get("part_uid",""))
	check("race_receipt_points_to_real_inventory_item",
		economy.get_upgrade_item(awarded_uid).get("template","") == \
		str((result.get("part",{}) as Dictionary).get("id","")))
	var old_inventory_count := economy.upgrade_inventory.size()
	check("same_race_cannot_duplicate_loot",
		str(economy.record_completed_race("upgrade-test-first-race",12.5).result)
		== "invalid_or_duplicate" and economy.upgrade_inventory.size() == old_inventory_count)
	# The real first reward now uses its actual rarity weights. Use an
	# explicit Common engine for the independent Common/rare unlock tests.
	economy.upgrade_inventory.append({"uid":"up-9000","template":"engine-street-common"})
	awarded_uid="up-9000"
	check("fresh_car_cannot_equip_common_before_level_ten",
		economy.install_part(Ownership.STARTER_ID,awarded_uid) == "level_locked")
	var rewarded: Dictionary = Parts.get_part(str(economy.get_upgrade_item(awarded_uid).get("template","")))
	check("reward_part_stats_are_explicit",not rewarded.is_empty() and \
		rewarded.get("modifiers",{}) is Dictionary and \
		not (rewarded.modifiers as Dictionary).is_empty())
	economy.car_xp[Ownership.STARTER_ID] = Progress.car_threshold(int(Progress.RARITY_THRESHOLDS[str(rewarded.rarity)]))
	check("rewarded_upgrade_unlocks_at_its_rarity_gate",
		economy.install_part(Ownership.STARTER_ID,awarded_uid) == "installed")
	var installed_slot := str(rewarded.slot)
	check("part_occupies_its_declared_slot",
		economy.equipped_uid(Ownership.STARTER_ID,installed_slot) == awarded_uid and \
		economy.installed_templates(Ownership.STARTER_ID).size() == 1)
	var entry := Catalog.find_by_id(Ownership.STARTER_ID)
	var base: VehicleConfig = Catalog.make_configuration(entry)
	var upgraded: VehicleConfig = Catalog.make_configuration(entry)
	economy.apply_car_upgrades(upgraded,Ownership.STARTER_ID)
	var changed_some_stat := false
	for field in rewarded.modifiers:
		changed_some_stat = changed_some_stat or \
			not is_equal_approx(float(base.get(str(field))),float(upgraded.get(str(field))))
	check("installed_upgrades_change_real_vehicle_physics",changed_some_stat)
	var before_values := {}
	for field in rewarded.modifiers:
		before_values[str(field)] = float(upgraded.get(str(field)))
	economy.apply_car_upgrades(upgraded,Ownership.STARTER_ID)
	var applied_twice := false
	for field in rewarded.modifiers:
		if not is_equal_approx(float(before_values[str(field)]),float(upgraded.get(str(field)))):
			applied_twice = true
	# The modifier API requires a stock config. The garage rebuild always
	# provides it; applying twice to the same config is intentionally additive.
	var fresh: VehicleConfig = Catalog.make_configuration(entry)
	economy.apply_car_upgrades(fresh,Ownership.STARTER_ID)
	check("fresh_stock_rebuild_is_stable_and_repeatable",
		is_equal_approx(float(fresh.get(str(rewarded.modifiers.keys()[0]))),
			float(before_values[str(rewarded.modifiers.keys()[0])])))
	# Compare specializations with an identical untouched chassis.
	var grip_part := Parts.get_part("suspension-grip-common")
	var drift_part := Parts.get_part("suspension-drift-common")
	var grip: VehicleConfig = Catalog.make_configuration(entry)
	var drift: VehicleConfig = Catalog.make_configuration(entry)
	Parts.apply_to_config(grip,[grip_part])
	Parts.apply_to_config(drift,[drift_part])
	check("grip_suspension_has_higher_cornering_stiffness",
		grip.cornering_stiffness > drift.cornering_stiffness)
	check("drift_suspension_increases_steering_and_reduces_rear_grip",
		drift.max_steer_degrees > grip.max_steer_degrees and \
		drift.rear_grip_balance < grip.rear_grip_balance)
	grip = Catalog.make_configuration(entry)
	drift = Catalog.make_configuration(entry)
	Parts.apply_to_config(grip,[Parts.get_part("tires-grip-common")])
	Parts.apply_to_config(drift,[Parts.get_part("tires-drift-common")])
	check("grip_tires_have_more_lateral_grip",
		grip.tire_grip*grip.rear_grip_balance > drift.tire_grip*drift.rear_grip_balance)
	check("drift_tires_increase_slide_recovery",
		drift.countersteer_assist > grip.countersteer_assist)
	economy.upgrade_inventory.append({"uid":"up-9001","template":"suspension-drift-rare"})
	check("rare_parts_locked_below_car_level_30",
		economy.install_part(Ownership.STARTER_ID,"up-9001") == "level_locked")
	economy.car_xp[Ownership.STARTER_ID] = Progress.car_threshold(30)
	check("rare_parts_install_at_car_level_30",
		economy.install_part(Ownership.STARTER_ID,"up-9001") == "installed")
	check("garage_can_unequip_a_part_without_losing_it",
		economy.unequip_part(Ownership.STARTER_ID,"suspension") == "removed" and \
		not economy.get_upgrade_item("up-9001").is_empty() and \
		economy.equipped_uid(Ownership.STARTER_ID,"suspension").is_empty())
	check("cannot_equip_nonexistent_inventory_item",
		economy.install_part(Ownership.STARTER_ID,"forged-item") == "unknown_part")
	check("can_earn_purchasable_second_car_for_different_loadout",
		economy.purchase("dodge-neon") == "purchased")
	var second_car := "dodge-neon"
	economy.car_xp[second_car] = Progress.car_threshold(30)
	check("one_physical_part_cannot_be_equipped_on_two_cars",
		economy.install_part(second_car,awarded_uid) == "equipped_elsewhere")
	check("unequipping_allows_transfer_to_another_owned_car",
		economy.unequip_part(Ownership.STARTER_ID,installed_slot) == "removed" and \
		economy.install_part(second_car,awarded_uid) == "installed")
	check("each_car_retains_its_independent_upgrade_slots",
		economy.installed_templates(Ownership.STARTER_ID).is_empty() and \
		economy.installed_templates(second_car).size() == 1)
	# Exercise actual UI and character config while parked at an authored garage.
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	var car: VehicleController2D = game.vehicle
	car.set_physics_process(false)
	var garage: CanvasLayer = game.get_node("VehicleSelector")
	garage.inventory = economy
	# The garage intentionally no longer contains an upgrades menu.
	# The separate quick-upgrades overlay owns the six-slot equipment UI.
	var quick: CanvasLayer = game.quick_upgrades
	quick.economy = economy
	quick.vehicle = car
	economy.changed.connect(quick.refresh)
	var garage_marker: Dictionary={}
	for marker in game.authored_map_markers.markers:
		if str(marker.type)=="garage":garage_marker=marker;break
	check("active_map_has_authored_garage_access",not garage_marker.is_empty())
	if garage_marker.is_empty():quit(1);return
	car.global_position=Vector2(float(garage_marker.x),float(garage_marker.y))*PPM
	car.linear_velocity = Vector2.ZERO
	car.velocity = Vector2.ZERO
	garage.open_menu()
	check("garage_is_cars_only_without_removed_upgrade_tab",
		garage.overlay.visible and
		garage.overlay.find_child("UpgradesTab",true,false)==null)
	garage.close_menu()
	quick.open_menu()
	check("quick_upgrades_has_six_hot_swap_slots_outside_garage",
		quick.overlay.visible and quick.inventory_categories.size()==Parts.all_slots().size() and quick.picker.is_visible_in_tree())
	quick._open_slot("suspension")
	check("quick_upgrades_lists_owned_parts_for_chosen_slot",
		quick.picker_title.text.contains("OWNED PARTS"))
	# Swapping parts through the current quick-upgrades UI applies the
	# same stock-relative deltas to actual in-game vehicle physics.
	quick._install_uid("up-9001")
	var current_part := Parts.get_part(str(economy.get_upgrade_item("up-9001").get("template","")))
	var stock: VehicleConfig = Catalog.make_configuration(entry)
	var expected: VehicleConfig = Catalog.make_configuration(entry)
	Parts.apply_to_config(expected,[current_part])
	var key := str(current_part.modifiers.keys()[0])
	check("quick_upgrade_install_applies_to_live_driving_physics",
		is_equal_approx(float(car.config.get(key)),float(expected.get(key))) and \
		not is_equal_approx(float(stock.get(key)),float(car.config.get(key))))
	quick._unequip_selected()
	check("quick_upgrade_unequip_restores_stock_driving_stat",
		is_equal_approx(float(car.config.get(key)),float(stock.get(key))))
	quick.close_menu()
	# Real persistence across a process restart, with restoration of any
	# prior user save after the test completes.
	var path := Ownership.SAVE_PATH
	var had_save := FileAccess.file_exists(path)
	var original := FileAccess.get_file_as_bytes(path) if had_save else PackedByteArray()
	var persisted := Ownership.new(false)
	persisted.persist_enabled = true
	persisted.owned[second_car] = true
	persisted.car_xp[second_car] = Progress.car_threshold(30)
	persisted.upgrade_inventory = [{"uid":"up-12","template":"tires-grip-rare"},
		Parts.make_item("suspension-drift-uncommon","up-13","save-test-run")]
	persisted.upgrade_inventory[1]["locked"] = true
	persisted.next_part_uid = 14
	persisted.upgrade_loadouts = {second_car:{"tires":"up-12"}}
	check("upgrades_persist_to_existing_ownership_file",persisted.save())
	var reloaded := Ownership.new()
	check("saved_inventory_restores_both_unique_parts",
		reloaded.upgrade_inventory.size() == 2 and \
		reloaded.get_upgrade_item("up-12").template == "tires-grip-rare")
	check("saved_roll_and_lock_restore",Parts.resolve_item(reloaded.get_upgrade_item("up-13"))==Parts.resolve_item(persisted.get_upgrade_item("up-13")) and bool(reloaded.get_upgrade_item("up-13").get("locked",false)))
	check("per_car_loadout_restores_at_eligible_level",
		reloaded.equipped_uid(second_car,"tires") == "up-12" and \
		reloaded.installed_templates(second_car).size() == 1 and \
		reloaded.equipped_uid(Ownership.STARTER_ID,"tires") == "")
	check("serialized_next_item_identifier_is_not_reused",
		reloaded.next_part_uid >= 14)
	# A save created with the retired ten-slot catalog may still contain
	# ECU, Intake, Exhaust or Brakes. Ignore obsolete inventory/loadouts
	# while retaining eligible parts, unique IDs and all vehicle progress.
	var old_slots := ConfigFile.new()
	old_slots.set_value("economy","balance",32000)
	old_slots.set_value("economy","owned_ids",[Ownership.STARTER_ID])
	old_slots.set_value("economy","active_id",Ownership.STARTER_ID)
	var old_car_xp: Dictionary = {}
	old_car_xp[Ownership.STARTER_ID] = Progress.car_threshold(10)
	old_slots.set_value("progression","car_xp",old_car_xp)
	old_slots.set_value("upgrades","inventory",[
		{"uid":"up-41","template":"engine-street-common"},
		{"uid":"up-42","template":"ecu-street-common"},
		{"uid":"up-43","template":"brakes-street-common"},
		{"uid":"up-44","template":"turbo-balanced-common"}])
	var old_car_loadouts: Dictionary = {}
	old_car_loadouts[Ownership.STARTER_ID] = {
		"engine":"up-41", "ecu":"up-42",
		"brakes":"up-43", "turbo":"up-44"}
	old_slots.set_value("upgrades","loadouts",old_car_loadouts)
	old_slots.set_value("upgrades","next_uid",45)
	check("previous_ten_slot_save_written",old_slots.save(path) == OK)
	var six_slot_save := Ownership.new()
	check("old_removed_parts_and_loadouts_pruned_on_load",
		six_slot_save.upgrade_inventory.size() == 2 and
		six_slot_save.get_upgrade_item("up-42").is_empty() and
		six_slot_save.get_upgrade_item("up-43").is_empty() and
		six_slot_save.equipped_uid(Ownership.STARTER_ID,"ecu").is_empty() and
		six_slot_save.equipped_uid(Ownership.STARTER_ID,"brakes").is_empty())
	check("compatible_parts_and_ids_survive_migration",
		six_slot_save.equipped_uid(Ownership.STARTER_ID,"engine") == "up-41" and
		six_slot_save.equipped_uid(Ownership.STARTER_ID,"turbo") == "up-44" and
		six_slot_save.next_part_uid >= 45 and
		six_slot_save.active_car_level() == 10)
	check("pruned_save_can_be_saved_again",six_slot_save.save())
	var migrated_six := Ownership.new()
	check("retired_parts_stay_removed_after_resaving",
		migrated_six.upgrade_inventory.size() == 2 and
		migrated_six.installed_templates(Ownership.STARTER_ID).size() == 2 and
		migrated_six.next_part_uid >= 45)
	var legacy := ConfigFile.new()
	legacy.set_value("economy","balance",32000)
	legacy.set_value("economy","owned_ids",[Ownership.STARTER_ID])
	legacy.set_value("economy","active_id",Ownership.STARTER_ID)
	legacy.save(path)
	var migrated := Ownership.new()
	check("older_saves_migrate_without_losing_cars_or_progress",
		migrated.owns(Ownership.STARTER_ID) and migrated.upgrade_inventory.is_empty()
		and migrated.upgrade_loadouts.is_empty())
	if had_save:
		var handle := FileAccess.open(path,FileAccess.WRITE)
		if handle != null:
			handle.store_buffer(original)
			handle.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("RACE EARNED UPGRADES: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
