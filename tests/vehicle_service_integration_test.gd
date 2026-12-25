extends SceneTree
## Test real service interactions without modifying a player's normal save.
const PlayerScene = preload("res://scenes/vehicle.tscn")
const Service = preload("res://scripts/world/vehicle_damage_service.gd")
const Dashboard = preload("res://scripts/ui/vehicle_dashboard.gd")
const Damage = preload("res://scripts/vehicle/vehicle_damage.gd")
const Markers = preload("res://scripts/world/authored_map_markers.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Rules = preload("res://scripts/vehicle/vehicle_service_rules.gd")
const TEST_SAVE := "user://streetbound_service_test_resources.cfg"
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures.append(label)

func run() -> void:
	check("station_cap", Rules.station_repair_target(10.0) == 50.0
		and Rules.station_repair_target(70.0) == 70.0)
	check("station_fee_small", Rules.station_repair_fee(10.0) == 185
		and Rules.station_repair_fee(50.0) == 0)
	check("garage_priority", Rules.service_type(true, true) == "garage")

	var player: VehicleController2D = PlayerScene.instantiate()
	player.external_input = true
	root.add_child(player)
	await physics_frame
	var inventory = Ownership.new(false)
	var marker_node = Markers.new()
	marker_node.world_id = "service-fixture"
	var station: Dictionary = {"type":"fuel","name":"Service Test","x":0.0,"y":0.0,
		"properties":{"radius_m":12.0}}
	marker_node.markers.append(station)
	var dash:=Dashboard.new()
	dash.vehicle=player
	root.add_child(dash)
	var service = Service.new()
	service.dashboard=dash
	service.player = player
	service.economy = inventory
	service.authored_markers = marker_node
	service.resource_save_path = TEST_SAVE
	root.add_child(service)
	check("startup_full_health_and_fuel", service.damage.integrity == 100.0
		and service.damage.current_health_points() == float(player.config.max_health_points)
		and service.fuel.remaining == service.fuel.capacity
		and player.damage_drive_fraction == 1.0 and player.fuel_drive_fraction == 1.0)
	await process_frame
	service.set_physics_process(false)
	check("station_detected", service._location_type() == "station")
	# Actual controller/barrier collision (normal impulse above 30 MPH),
	# through the real connected service and the real driving HUD ring.
	player.set_physics_process(false)
	var barrier:=StaticBody2D.new()
	barrier.position=Vector2(270,1000)
	var blocker:=CollisionShape2D.new()
	var box:=RectangleShape2D.new()
	box.size=Vector2(20,320)
	blocker.shape=box
	barrier.add_child(blocker)
	root.add_child(barrier)
	await physics_frame
	var contacts:Array[float]=[]
	var record:=func(speed:float,_point:Vector2,_normal:Vector2,_velocity:Vector2):contacts.append(speed)
	player.damage_contact.connect(record)
	for prior_notice in ["","LOW FUEL"]:
		contacts.clear()
		player.reset_vehicle()
		player.position=Vector2(200,1000)
		player.rotation=PI*.5
		player.linear_velocity=Vector2.RIGHT*60.0*Damage.MPS_PER_MPH
		service.damage.repair()
		service._apply_drive_condition()
		service.notice=prior_notice
		service.notice_remaining=0.0 if prior_notice.is_empty() else 3.0
		for frame in 40:
			await physics_frame
			player.step_vehicle(1.0/120.0,Vector4.ZERO)
			if not contacts.is_empty():break
		service._process(0.0)
		check("real_60mph_contact_damages_and_updates_actual_ring_"+prior_notice,not contacts.is_empty() and contacts[0]>Damage.MIN_DAMAGING_IMPACT_MPS and service.damage.integrity<100.0 and is_equal_approx(dash.engine_fraction,service.damage.health_fraction()) and dash.engine_label.text=="%d%%"%roundi(service.damage.integrity) and dash.engine_label.text!="100%")
		check("impact_never_creates_or_overwrites_top_left_toast_"+prior_notice,service.notice==prior_notice and not service.readout.text.contains("IMPACT") and (not service.notice_panel.visible if prior_notice.is_empty() else service.notice_panel.visible and service.readout.text.contains(prior_notice)))
		check("world_anchored_damage_number_preserved_"+prior_notice,is_instance_valid(player.get_node_or_null("DamageNumbers")))
	player.damage_contact.disconnect(record)
	barrier.queue_free()
	service.notice="";service.notice_remaining=0.0
	service.damage.integrity=0.0
	service._apply_drive_condition();service._process(0.0)
	check("critical_engine_disabled_status_remains",service.notice_panel.visible and service.readout.text.contains("ENGINE DISABLED") and dash.engine_label.text=="0%" and player.damage_drive_fraction==0.0)
	service.damage.repair();service.fuel.remaining=0.0
	service._apply_drive_condition();service._process(0.0)
	check("empty_fuel_or_charge_status_remains",service.notice_panel.visible and service.readout.text.contains("OUT OF ") and dash.fuel_label.text=="0%" and player.fuel_drive_fraction==0.0)
	service.fuel.refill();service._apply_drive_condition();service._update_gauges()
	player.reset_vehicle()
	player.position=Vector2.ZERO
	player.set_physics_process(true)
	await physics_frame
	var original_capacity: int = service.damage.max_health_points
	service.damage.max_health_points = 3600
	service.damage.integrity = 15.0
	service._apply_drive_condition()
	service._update_gauges()
	check("large_car_normalized_visual_and_drive_condition",
		is_equal_approx(service.damage.current_health_points(), 540.0)
		and is_equal_approx(float(service.engine_smoke.get("engine_health")), 15.0)
		and is_equal_approx(float(service.gauges.get("engine_fraction")), 0.15)
		and is_equal_approx(player.damage_drive_fraction, 0.95))
	service.damage.max_health_points = original_capacity

	service.damage.integrity = 10.0
	var original_balance: int = inventory.balance
	var charged: int = Rules.station_repair_fee(10.0)
	check("paid_station_repair", service.try_repair()
		and is_equal_approx(service.damage.integrity, 50.0)
		and inventory.balance == original_balance - charged)
	original_balance = inventory.balance
	check("station_cannot_exceed_50", not service.try_repair()
		and service.damage.integrity == 50.0
		and inventory.balance == original_balance)

	marker_node.markers.clear()
	marker_node.markers.append({"type":"garage","name":"Test Garage","x":0.0,"y":0.0,
		"properties":{"radius_m":12.0}})
	inventory.balance = 0
	check("garage_repairs_free_even_with_zero_cash", service.try_repair()
		and service.damage.integrity == 100.0 and inventory.balance == 0)
	service.fuel.remaining = 3.0
	check("garage_refuels_for_free", service.try_refuel()
		and service.fuel.remaining == service.fuel.capacity and inventory.balance == 0)
	service.fuel.remaining = 0.0
	check("full_health_empty_tank_at_garage_has_recovery", service.try_repair()
		and service.damage.integrity == 100.0
		and service.fuel.fraction() == 1.0 and inventory.balance == 0)
	# A garage requiring purchase cannot supply resources until access is granted.
	var property := {"id":"garage-test","type":"garage","name":"Purchasable Garage","x":0.0,"y":0.0,
		"properties":{"radius_m":12.0,"garage_requires_purchase":true,"garage_price":200}}
	marker_node.markers.clear()
	marker_node.markers.append(property)
	inventory.balance = 100
	service.damage.integrity = 35.0
	service.fuel.remaining = 2.0
	service._auto_service_garage()
	check("unowned_garage_does_not_service",service.damage.integrity == 35.0 and service.fuel.remaining == 2.0)
	check("garage_purchase_requires_cash",inventory.purchase_garage(marker_node.world_id,property)=="insufficient_funds")
	inventory.balance = 500
	check("garage_purchase_grants_access_once",inventory.purchase_garage(marker_node.world_id,property)=="purchased"
		and inventory.balance == 300 and inventory.purchase_garage(marker_node.world_id,property)=="owned"
		and inventory.balance == 300 and not inventory.owns_garage("other-map","garage-test"))
	service._auto_service_garage()
	check("owned_garage_automatically_services_for_free", service.damage.integrity == 100.0
		and service.fuel.fraction() == 1.0 and inventory.balance == 300)
	service.damage.integrity = 80.0
	service._auto_service_garage()
	check("garage_does_not_repeat_service_every_tick",service.damage.integrity == 80.0)
	player.position = Vector2(500.0,0.0)
	service._auto_service_garage()
	player.position = Vector2.ZERO
	service._auto_service_garage()
	check("returning_to_garage_services_again",service.damage.integrity == 100.0)
	service.fuel.remaining = 3.0

	marker_node.markers.clear()
	marker_node.markers.append(station)
	inventory.balance = 500
	var fuel_price: int = service.fuel.refill_cost(Service.GAS_PRICE_PER_LITRE)
	check("gas_station_refuels_for_cash", service.try_refuel()
		and service.fuel.fraction() == 1.0 and inventory.balance == 500 - fuel_price)
	check("already_full_not_charged", not service.try_refuel()
		and inventory.balance == 500 - fuel_price)
	service.fuel.remaining = 1.0
	inventory.balance = 5
	check("limited_cash_buys_partial_fuel", service.try_refuel()
		and service.fuel.remaining > 1.0
		and service.fuel.remaining < service.fuel.capacity
		and inventory.balance == 0)

	service.damage.integrity = 42.0
	service.fuel.remaining = 2.0
	player.reset_vehicle()
	check("reset_preserves_resources", service.damage.integrity == 42.0
		and service.fuel.remaining == 2.0)
	player.position = Vector2(500.0, 0.0)
	check("far_away_cannot_use_station", service._location_type().is_empty())
	player.position = Vector2.ZERO
	player.linear_velocity = Vector2(3.0, 0.0)
	check("moving_car_cannot_repair", service._location_type().is_empty())
	player.linear_velocity = Vector2.ZERO

	# No access to a service location and a dead vehicle: a limited tow
	# avoids soft-locking, but does not grant free full health or a full tank.
	marker_node.markers.clear()
	inventory.balance = 0
	service.damage.integrity = 0.0
	service.fuel.remaining = 0.0
	check("stranded_no_cash_tow_available", service.try_repair()
		and service.damage.integrity == 35.0
		and service.fuel.fraction() >= 0.08
		and inventory.balance == 0)
	check("fuel_stored_for_equipped_car", service.fuel_by_car.has(inventory.active_id))
	service.damage.integrity = 0.0
	service.fuel.remaining = 0.0
	service.impound_recovery()
	check("impound_never_full_repairs", service.damage.integrity == 35.0
		and service.fuel.fraction() >= 0.08)
	var saved_fuel: float = service.fuel.remaining
	var saved_integrity: float = service.damage.integrity

	root.remove_child(service)
	service.queue_free()
	await process_frame
	var reloaded = Service.new()
	reloaded.player = player
	reloaded.economy = inventory
	reloaded.authored_markers = marker_node
	reloaded.resource_save_path = TEST_SAVE
	var persisted := ConfigFile.new()
	check("resources_saved_during_gameplay", persisted.load(TEST_SAVE) == OK
		and is_equal_approx(float(persisted.get_value("resources","integrity",{}).get(inventory.active_id,-1.0)), saved_integrity)
		and is_equal_approx(float(persisted.get_value("resources","fuel",{}).get(inventory.active_id,-1.0)), saved_fuel))
	var startup_balance: int = inventory.balance
	root.add_child(reloaded)
	reloaded.set_physics_process(false)
	check("new_session_restores_full_resources_for_free",
		reloaded.damage.integrity == 100.0
		and reloaded.damage.current_health_points() == float(player.config.max_health_points)
		and reloaded.fuel.remaining == reloaded.fuel.capacity
		and player.damage_drive_fraction == 1.0 and player.fuel_drive_fraction == 1.0
		and inventory.balance == startup_balance)
	check("startup_clears_smoke_and_updates_gauges",
		is_equal_approx(float(reloaded.engine_smoke.get("engine_health")),100.0)
		and is_equal_approx(float(reloaded.gauges.get("engine_fraction")),1.0)
		and is_equal_approx(float(reloaded.gauges.get("fuel_fraction")),1.0))
	reloaded.damage.integrity = 43.0
	reloaded.fuel.remaining = 2.0
	reloaded._save_resources()
	reloaded._configure_active_car()
	check("ordinary_car_configuration_preserves_saved_resources",
		reloaded.damage.integrity == 43.0 and reloaded.fuel.remaining == 2.0)
	root.remove_child(reloaded)
	reloaded.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	player.queue_free()
	marker_node.free()
	print("GARAGE/FUEL SERVICE: %d failures" % failures.size())
	quit(1 if not failures.is_empty() else 0)
