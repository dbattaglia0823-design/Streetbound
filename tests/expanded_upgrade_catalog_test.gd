extends SceneTree
## Six-slot upgrade catalog integrity, active race loot and meaningful tradeoffs.
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress = preload("res://scripts/vehicle/race_progression.gd")
const Powertrain = preload("res://scripts/vehicle/powertrain_dynamics.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, success: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if success else "FAIL", label, str(detail)])
	if not success:
		failures.append(label)

func stat(template_id: String, field: String) -> float:
	var part := Parts.get_part(template_id)
	var mods: Dictionary = part.get("modifiers",{})
	return float(mods.get(field,0.0))


func _run() -> void:
	check("grip_braking_bonus_scales_by_rarity",is_equal_approx(Parts.tire_braking_bonus(Parts.get_part("tires-grip-common")),.03) and is_equal_approx(Parts.tire_braking_bonus(Parts.get_part("tires-grip-legendary")),.08))
	check("drag_braking_bonus_modest",is_equal_approx(Parts.tire_braking_bonus(Parts.get_part("tires-drag-legendary")),.025))
	check("non_tire_has_no_braking_bonus",Parts.tire_braking_bonus(Parts.get_part("engine-street-common"))==0.0)
	var braking_config := VehicleConfig.new()
	Parts.apply_to_config(braking_config,[Parts.get_part("tires-grip-legendary")])
	check("hidden_braking_bonus_applied",is_equal_approx(braking_config.tire_braking_bonus,.08))
	Parts.apply_to_config(braking_config,[])
	check("hidden_braking_bonus_removed",braking_config.tire_braking_bonus==0.0)
	check("comparison_higher_power_green",Parts.comparison_direction("engine_power_kw",100,120)==1)
	check("comparison_lower_power_red",Parts.comparison_direction("engine_power_kw",120,100)==-1)
	check("comparison_lower_weight_green",Parts.comparison_direction("mass_kg",1400,1300)==1)
	check("comparison_slower_shift_red",Parts.comparison_direction("shift_duration",.1,.2)==-1)
	check("comparison_lower_refill_green",Parts.comparison_direction("nitrous_recharge_seconds",20,15)==1)
	check("comparison_unchanged_neutral",Parts.comparison_direction("engine_power_kw",100,100)==0)
	check("comparison_gearing_tradeoff_neutral",Parts.comparison_direction("final_drive",3,4)==0)
	var all_parts: Dictionary = Parts.all()
	check("catalog_has_155_unique_templates",all_parts.size()==155)
	check("only_six_live_upgrade_slots",Parts.SLOTS == ["engine","turbo","transmission","tires","suspension","nitrous"])
	var complete := true
	for slot in Parts.SLOTS:
		for rarity in Parts.RARITIES:
			var count := 0
			var specialties: Dictionary = {}
			for part in Parts.in_slot(slot):
				if str(part.rarity)!=rarity:
					continue
				count += 1
				specialties[str(part.specialty)] = true
			var expected:=7 if slot in ["tires","suspension"] else 5 if slot=="turbo" else 4
			complete = complete and count==expected and specialties.size()==expected
	check("all_specializations_in_each_of_five_rarities",complete)
	var legacy := 0
	var future := 0
	var modifiers_valid := true
	var event_metadata_valid := true
	for part in all_parts.values():
		var reward_sources: Variant = part.get("reward_sources",[])
		event_metadata_valid = event_metadata_valid and \
			reward_sources is Array and not reward_sources.is_empty() and \
			str(part.get("role","")).length() >= 12
		if reward_sources is Array:
			for source_tag in reward_sources:
				event_metadata_valid = event_metadata_valid and \
					Parts.EVENT_TYPES.has(str(source_tag))
		if bool(part.get("race_drop_enabled",true)):
			legacy += 1
		else:
			future += 1
		var mods: Dictionary = part.get("modifiers",{})
		modifiers_valid = modifiers_valid and not mods.is_empty()
		for field in mods:
			modifiers_valid = modifiers_valid and Parts.FIELD_LABELS.has(str(field)) and \
				(typeof(mods[field]) == TYPE_FLOAT or typeof(mods[field]) == TYPE_INT)
	check("all_155_specialist_templates_can_drop",legacy==155 and future==0,
		[legacy,future])
	check("new_modifier_fields_all_supported_by_physics",modifiers_valid)
	check("all_parts_tagged_for_active_reward_pools",event_metadata_valid)
	check("removed_slots_have_no_templates",
		Parts.in_slot("ecu").is_empty() and Parts.in_slot("intake").is_empty() and \
		Parts.in_slot("exhaust").is_empty() and Parts.in_slot("brakes").is_empty() and \
		Parts.get_part("ecu-street-common").is_empty() and \
		Parts.get_part("brakes-street-legendary").is_empty())
	check("old_ten_slot_ui_script_is_gone",
		not FileAccess.file_exists("res://scripts/ui/garage_upgrades.gd"))
	var valid_race_parts := true
	for rarity_seed in 90:
		var reward: Dictionary = Parts.reward_template("catalog-test-%d" % rarity_seed,50)
		valid_race_parts = valid_race_parts and not reward.is_empty() and \
			bool(reward.get("race_drop_enabled",true))
	check("general_rewards_draw_enabled_parts",valid_race_parts)
	var event_filtered := true
	for i in 30:
		var part: Dictionary = Parts.reward_template("drift-race-%d" % i,50,"drift")
		event_filtered = event_filtered and not part.is_empty() and \
			part.get("reward_sources",[]).has("drift") and \
			bool(part.get("race_drop_enabled",true))
	check("typed_drift_rewards_filter_to_drift_parts",event_filtered)
	check("unknown_event_types_never_award_unrelated_upgrades",
		Parts.reward_template("wrong-event",50,"unknown").is_empty())
	var all_pools := true
	for event_type in Parts.EVENT_TYPES:
		for seed in 80:
			var reward := Parts.reward_template("typed-%s-%d"%[event_type,seed],50,event_type)
			all_pools = all_pools and not reward.is_empty() and reward.get("reward_sources",[]).has(event_type)
	check("all_eight_reward_families_are_populated",all_pools)
	var engine_targets := [0.08,0.15,0.25,0.40,0.60]
	for i in Parts.RARITIES.size():
		var id := "engine-high-rpm-"+str(Parts.RARITIES[i]).to_lower()
		check("meaningful_engine_power_"+id,is_equal_approx(stat(id,"engine_power_kw"),float(engine_targets[i])))
	var empty_inventory := Ownership.new(false)
	check("no_new_parts_auto_awarded_or_owned",
		empty_inventory.upgrade_inventory.is_empty() and \
		empty_inventory.installed_templates(Ownership.STARTER_ID).is_empty())
	var sale := Ownership.new(false)
	sale.upgrade_inventory=[{"uid":"up-1","template":"engine-street-common"},{"uid":"up-2","template":"engine-street-common"}]
	sale.car_xp[Ownership.STARTER_ID]=Progress.car_threshold(10)
	check("spare_sale_setup",sale.install_part(Ownership.STARTER_ID,"up-1")=="installed")
	var balance_before := sale.balance
	check("cannot_sell_equipped_part",sale.sell_duplicate_part("up-1")=="not_sellable")
	check("duplicate_sale_credits_and_retains_installed_copy",sale.sell_duplicate_part("up-2")=="sold" and sale.balance==balance_before+600 and sale.upgrade_inventory.size()==1 and sale.equipped_uid(Ownership.STARTER_ID,"engine")=="up-1")
	sale.unequip_part(Ownership.STARTER_ID,"engine")
	check("can_sell_last_copy_after_unequip",sale.sell_parts(["up-1"])=="sold" and sale.balance==balance_before+1200 and sale.upgrade_inventory.is_empty())
	for id in ["engine-street-common","suspension-grip-rare",
			"tires-drift-legendary","transmission-street-epic"]:
		check("legacy_save_template_still_loads_"+id,
			not Parts.get_part(id).is_empty())
	# Inspect real stat application on the Ford Fiesta, initially N/A.
	var starter: Dictionary = Catalog.find_by_id(Ownership.STARTER_ID)
	var stock: VehicleConfig = Catalog.make_configuration(starter)
	var turbo: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(turbo,[Parts.get_part("turbo-quick-spool-common")])
	check("turbo_increases_real_boost_on_naturally_aspirated_car",
		turbo.boost_max_psi > stock.boost_max_psi and \
		turbo.engine_torque_nm > stock.engine_torque_nm)
	if stock.audio_induction=="naturally_aspirated":
		check("turbo_uses_existing_turbo_audio_profile",
			turbo.audio_induction=="turbo" and \
			turbo.audio_turbo_presence>stock.audio_turbo_presence)
	var nitro: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(nitro,[Parts.get_part("nitrous-endurance-common")])
	check("nitrous_has_real_tank_power_and_recharge_fields",
		nitro.nitrous_capacity_seconds>0.0 and \
		nitro.nitrous_torque_fraction>0.0 and \
		nitro.nitrous_recharge_seconds>0.0)
	# All four same-tier specializations must lead at a different stat.
	# This catches accidental return of a single all-purpose best engine
	# or gearset without pretending a theoretical stat proves track times.
	var specialized := true
	for rarity in Parts.RARITIES:
		var suffix := "-" + str(rarity).to_lower()
		specialized = specialized and \
			stat("engine-torque"+suffix,"engine_torque_nm") > \
			stat("engine-street"+suffix,"engine_torque_nm") and \
			stat("engine-high-rpm"+suffix,"engine_power_kw") > \
			stat("engine-street"+suffix,"engine_power_kw") and \
			stat("engine-lightweight"+suffix,"mass_kg") < 0.0
		specialized = specialized and \
			stat("turbo-quick-spool"+suffix,"boost_spool_seconds") < \
			stat("turbo-balanced"+suffix,"boost_spool_seconds") and \
			stat("turbo-peak-boost"+suffix,"engine_power_kw") > \
			stat("turbo-balanced"+suffix,"engine_power_kw") and \
			stat("turbo-midrange"+suffix,"engine_torque_nm") > \
			stat("turbo-peak-boost"+suffix,"engine_torque_nm")
		specialized = specialized and \
			stat("transmission-launch"+suffix,"final_drive") > \
			stat("transmission-street"+suffix,"final_drive") and \
			stat("transmission-street"+suffix,"shift_duration") < \
			stat("transmission-track"+suffix,"shift_duration") and \
			stat("transmission-top-speed"+suffix,"final_drive") < 0.0
		specialized = specialized and \
			stat("tires-grip"+suffix,"tire_grip") > \
			stat("tires-drag"+suffix,"tire_grip") and \
			stat("tires-drag"+suffix,"launch_grip_bonus") > 0.0 and \
			stat("tires-drift"+suffix,"rear_grip_balance") < 0.0
		specialized = specialized and \
			stat("suspension-grip"+suffix,"cornering_stiffness") > \
			stat("suspension-balanced"+suffix,"cornering_stiffness") and \
			stat("suspension-balanced"+suffix,"yaw_damping") > \
			stat("suspension-grip"+suffix,"yaw_damping") and \
			stat("suspension-precision"+suffix,"steering_response") > \
			stat("suspension-drift"+suffix,"steering_response")
		specialized = specialized and \
			stat("nitrous-sprint"+suffix,"nitrous_torque_fraction") > \
			stat("nitrous-rapid-refill"+suffix,"nitrous_torque_fraction") and \
			stat("nitrous-endurance"+suffix,"nitrous_capacity_seconds") > \
			stat("nitrous-rapid-refill"+suffix,"nitrous_capacity_seconds") and \
			stat("nitrous-rapid-refill"+suffix,"nitrous_recharge_seconds") < \
			stat("nitrous-endurance"+suffix,"nitrous_recharge_seconds")
	check("all_rarities_have_mechanical_specialization_tradeoffs",specialized)
	var lightweight: VehicleConfig = Catalog.make_configuration(starter)
	var forged: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(lightweight,[Parts.get_part("engine-lightweight-legendary")])
	Parts.apply_to_config(forged,[Parts.get_part("engine-street-legendary")])
	check("lightweight_engine_changes_real_mass_not_just_display",
		lightweight.mass_kg < forged.mass_kg and \
		lightweight.engine_power_kw < forged.engine_power_kw)
	var modeled_stock := Parts.dyno(stock,32)
	var modeled_forged := Parts.dyno(forged,32)
	check("dyno_has_actual_rpm_power_and_torque_samples",modeled_stock.rpm.size()==32 and modeled_stock.power_kw.size()==32 and modeled_stock.torque_nm.size()==32)
	var consistent := true
	for i in modeled_stock.rpm.size():
		consistent = consistent and is_equal_approx(float(modeled_stock.power_kw[i]),float(modeled_stock.torque_nm[i])*float(modeled_stock.rpm[i])*TAU/60000.0)
	check("dyno_power_matches_crank_torque_and_rpm",consistent)
	check("forged_engine_increases_modeled_peak_power",float(modeled_forged.peak_kw)>float(modeled_stock.peak_kw))
	check("comparison_reports_stock_and_candidate",Parts.comparison_text(stock,forged).contains("Rated power") and Parts.comparison_text(stock,forged).contains("Modeled dyno peak"))
	var grip_tire: VehicleConfig = Catalog.make_configuration(starter)
	var drag_tire: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(grip_tire,[Parts.get_part("tires-grip-legendary")])
	Parts.apply_to_config(drag_tire,[Parts.get_part("tires-drag-legendary")])
	var load_n := 13000.0
	var drag_launch := Powertrain.traction_force_n(
		drag_tire,load_n,1.0,1.0,"ASPHALT",0.0)
	var grip_launch := Powertrain.traction_force_n(
		grip_tire,load_n,1.0,1.0,"ASPHALT",0.0)
	var drag_fast := Powertrain.traction_force_n(
		drag_tire,load_n,1.0,1.0,"ASPHALT",35.0)
	var grip_fast := Powertrain.traction_force_n(
		grip_tire,load_n,1.0,1.0,"ASPHALT",35.0)
	check("drag_compound_wins_standing_launch_but_not_high_speed_grip",
		drag_launch > grip_launch and drag_fast < grip_fast and \
		drag_tire.tire_grip < grip_tire.tire_grip and \
		drag_tire.cornering_stiffness < grip_tire.cornering_stiffness)
	check("launch_bonus_has_no_effect_off_road",
		is_equal_approx(Powertrain.traction_force_n(
			drag_tire,load_n,0.65,1.0,"GRASS",0.0),
			Powertrain.traction_force_n(
			drag_tire,load_n,0.65,1.0,"GRASS",35.0)))
	# Every loose-surface family leads its matching tire/suspension category.
	var surfaces:=["GRAVEL","DIRT","SAND"]
	var base_grips:=[.58,.48,.40]
	# RS3 road-sport factory contact, independent of the upgrade implementation.
	var factory_contact:=[.95,.89,.80]
	for i in surfaces.size():
		var terrain: String=surfaces[i]
		var key:=terrain.to_lower()
		var base_grip: float=base_grips[i]
		var factory_grip:=base_grip*float(factory_contact[i])
		var previous:=factory_grip
		for rarity in Parts.RARITIES:
			var suffix: String="-"+str(rarity).to_lower()
			var tire: Dictionary=Parts.get_part("tires-"+key+suffix)
			var suspension: Dictionary=Parts.get_part("suspension-"+key+suffix)
			var terrain_build: VehicleConfig=Catalog.make_configuration(starter)
			Parts.apply_to_config(terrain_build,[tire,suspension])
			var effective:=terrain_build.effective_surface_grip(terrain,base_grip)
			check("terrain_build_progression_"+key+suffix,not tire.is_empty() and not suspension.is_empty() and effective>previous and effective<1.0 and terrain_build.paved_contact<1.0 and terrain_build.tire_tread_style==key)
			previous=effective
			var other_build: VehicleConfig=Catalog.make_configuration(starter)
			var other: String=str(surfaces[(i+1)%surfaces.size()]).to_lower()
			Parts.apply_to_config(other_build,[Parts.get_part("tires-"+other+suffix),Parts.get_part("suspension-"+other+suffix)])
			check("matching_terrain_build_beats_other_"+key+suffix,effective>other_build.effective_surface_grip(terrain,base_grip))
		check("stock_contact_calibrated_"+key,is_equal_approx(stock.effective_surface_grip(terrain,base_grip),factory_grip))
		# Rebuilding an unequipped car must restore the calibrated baseline.
		var restored: VehicleConfig=Catalog.make_configuration(starter)
		Parts.apply_to_config(restored,[])
		check("stock_contact_restored_"+key,is_equal_approx(restored.effective_surface_grip(terrain,base_grip),factory_grip))
	var rapid: VehicleConfig = Catalog.make_configuration(starter)
	var endurance: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(rapid,[Parts.get_part("nitrous-rapid-refill-legendary")])
	Parts.apply_to_config(endurance,[Parts.get_part("nitrous-endurance-legendary")])
	check("rapid_refill_short_bursts_have_faster_real_recharge",
		rapid.nitrous_capacity_seconds < endurance.nitrous_capacity_seconds and \
		rapid.nitrous_recharge_seconds < endurance.nitrous_recharge_seconds and \
		rapid.nitrous_torque_fraction > endurance.nitrous_torque_fraction)
	var launch_box: VehicleConfig = Catalog.make_configuration(starter)
	var fast_box: VehicleConfig = Catalog.make_configuration(starter)
	Parts.apply_to_config(launch_box,[Parts.get_part("transmission-launch-legendary")])
	Parts.apply_to_config(fast_box,[Parts.get_part("transmission-street-legendary")])
	check("launch_gearing_increases_ratio_but_fast_shifts_still_win_at_shifts",
		launch_box.final_drive > fast_box.final_drive and \
		launch_box.shift_duration > fast_box.shift_duration)
	var car: VehicleController2D = load("res://scenes/vehicle.tscn").instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	car.external_input = true
	car.config = nitro
	car.on_upgrade_config_changed()
	var tank_before: float = car.nitrous_fuel_seconds
	car.nitrous_requested = true
	for i in 5:
		car.step_vehicle(1.0/60.0,Vector4(1.0,0.0,0.0,0.0))
	check("pressing_nitrous_drains_tank_and_activates_torque",
		car.nitrous_active and car.nitrous_fuel_seconds<tank_before,
		[car.nitrous_active,car.nitrous_fuel_seconds])
	var tank_after_burn: float = car.nitrous_fuel_seconds
	car.nitrous_requested = false
	for i in 6:
		car.step_vehicle(1.0/60.0,Vector4(1.0,0.0,0.0,0.0))
	check("releasing_nitrous_recharges_tank",
		not car.nitrous_active and car.nitrous_fuel_seconds>tank_after_burn)
	car.config = stock
	car.on_upgrade_config_changed(nitro.nitrous_capacity_seconds)
	car.nitrous_requested = true
	car.step_vehicle(1.0/60.0,Vector4(1.0,0.0,0.0,0.0))
	check("no_installed_nitrous_means_no_temporary_power",
		not car.nitrous_active)
	car.queue_free()
	print("EXPANDED UPGRADE CATALOG: ",
		"PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
