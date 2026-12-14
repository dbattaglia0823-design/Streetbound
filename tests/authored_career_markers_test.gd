extends SceneTree
## Race career prerequisites, persistence in memory, first/repeat rewards,
## and marker cross-links use the exact runtime rules and editor schema.
const Rules=preload("res://scripts/world/authored_event_rules.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
var failures: Array[String]=[]

func _initialize() -> void:call_deferred("_run")

func check(label: String,ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)

func base_race(id: String) -> Dictionary:
	return {"id":id,"name":"Career Race","mode":"sprint",
		"points":[{"x":100.0,"y":100.0},{"x":300.0,"y":100.0}],
		"laps":1,"reward_cash":500,"reward_player_xp":200,"reward_car_xp":100,
		"first_win_reward_cash":3000,"first_win_reward_player_xp":1000,
		"first_win_reward_car_xp":500,"category":"street","difficulty":"amateur",
		"repeatable":true,"required_player_level":1,"required_car_level":1,
		"prerequisite_races":[],"required_vehicle_ids":[]}

func marker(id: String,kind: String,props: Dictionary={}) -> Dictionary:
	return {"id":id,"name":id,"type":kind,"x":100.0,"y":100.0,
		"rotation":0.0,"properties":props}

func _run() -> void:
	var first:=base_race("race-1")
	var next:=base_race("race-2")
	next.prerequisite_races=["race-1"]
	next.required_player_level=3
	next.required_vehicle_ids=["audi-rs3"]
	check("career_chain_valid",Rules.valid_graph([first,next]))
	var bad: Dictionary=first.duplicate(true)
	bad.prerequisite_races=["race-2"]
	check("cyclic_prerequisites_rejected",not Rules.valid_graph([bad,next]))
	check("unknown_prerequisites_rejected",not Rules.valid_graph([next]))
	var economy:=Economy.new(false)
	var gated:=base_race("race-level-test")
	gated.required_player_level=economy.player_level()+1
	check("driver_level_lock_explains_required_level",Rules.lock_reason(gated,economy,"map-a")=="REQUIRES DRIVER LEVEL %d"%int(gated.required_player_level))
	gated.required_player_level=economy.player_level()
	check("race_unlocks_at_exact_required_driver_level",Rules.lock_reason(gated,economy,"map-a").is_empty())
	check("prerequisite_blocks_uncompleted_event",
		Rules.lock_reason(next,economy,"map-a")!="")
	var cash_before: int=economy.balance
	var win: Dictionary=economy.record_authored_race("authored-career-test-run-0001",42.0,first,"map-a::race-1")
	check("first_win_pays_regular_and_bonus",
		win.get("result","")=="completed" and bool(win.get("first_win",false)) and
		economy.balance==cash_before+3500 and
		economy.completed_event_count("map-a::race-1")==1 and
		economy.player_xp==1200)
	var repeated: Dictionary=economy.record_authored_race("authored-career-test-run-0002",40.0,first,"map-a::race-1")
	check("repeat_win_pays_only_repeat_reward",
		repeated.get("result","")=="completed" and not bool(repeated.get("first_win",true)) and
		economy.balance==cash_before+4000 and economy.completed_event_count("map-a::race-1")==2)
	var prior: int=economy.balance
	check("same_run_id_does_not_reaward",
		economy.record_authored_race("authored-career-test-run-0002",40.0,first,"map-a::race-1").get("result","")=="invalid_or_duplicate"
		and economy.balance==prior)
	check("different_world_same_race_id_keeps_separate_progress",
		economy.completed_event_count("map-b::race-1")==0)
	next.required_player_level=1
	next.required_car_level=1
	check("prerequisite_unlocks_after_first_win",Rules.lock_reason(next,economy,"map-a").is_empty())
	next.repeatable=false
	var second: Dictionary=economy.record_authored_race("authored-career-test-run-0003",39.0,next,"map-a::race-2")
	check("one_shot_event_records_completion",second.get("result","")=="completed")
	check("one_shot_reentry_blocked",not Rules.lock_reason(next,economy,"map-a").is_empty() and
		economy.record_authored_race("authored-career-test-run-0004",39.0,next,"map-a::race-2").get("result","")=="locked")
	var invalid:=base_race("race-3")
	invalid.required_vehicle_ids=["unknown-model"]
	check("invalid_player_vehicle_id_rejected",not Rules.valid_event(invalid))
	var markers: Array=[marker("marker-0","player_spawn"),
		marker("marker-1","mission",{"race_id":"race-1"}),
		marker("marker-2","fast_travel",{"required_race":"race-1"}),
		marker("marker-3","garage"),
		marker("marker-4","dealership",{"dealer_id":"dealer-1"}),
		marker("marker-5","traffic_spawn",{"traffic_weight":7})]
	check("linked_gameplay_markers_validate",
		MarkerRules.valid_links(markers,[first,next],[{"id":"dealer-1"}]))
	check("mission_link_to_missing_race_rejected",
		not MarkerRules.valid_links([marker("marker-1","mission",{"race_id":"race-404"})],[first],[]))
	check("marker_duplicate_player_spawns_rejected",
		not MarkerRules.valid_links([marker("marker-1","player_spawn"),
		marker("marker-2","player_spawn")],[first],[]))
	var session:=Session.new()
	session.doc={"format":"gdt.racing-world","version":2,"customMap":true,
		"name":"Career Test World","world":{"width":1000,"height":1000,"base":"grass"},
		"roads":[],"regions":[],"props":[],"markers":markers,"assets":[],
		"races":[first,next],"dealerships":[{"id":"dealer-1"}]}
	check("source_validation_checks_career_graph_and_links",session._valid_source(session.doc))
	var edited: bool=session.update_marker("marker-1",{"name":"Mission One",
		"properties":{"race_id":"race-2","enabled":true,"radius_m":12,"traffic_weight":3}})
	check("marker_editor_writes_undoable_source",edited and
		session.marker_at_id("marker-1").name=="Mission One")
	check("undo_restores_original_marker",session.undo() and
		session.marker_at_id("marker-1").name=="marker-1")
	var stock_id:=str(preload("res://scripts/vehicle/player_vehicle_catalog.gd").all()[0].id)
	check("linked_stock_updates_real_custom_shop",session.set_marker_dealer_stock("marker-4",[stock_id]) and session.dealership_at_id("dealer-1").inventory==[stock_id])
	var standalone:=session.add_marker(Vector2(300,300),"dealership")
	check("unlinked_marker_stock_persists",not standalone.is_empty() and session.set_marker_dealer_stock(standalone,[stock_id]) and session.marker_at_id(standalone).properties.dealer_inventory==[stock_id])
	check("marker_stock_rejects_unknown_and_duplicate_ids",not session.set_marker_dealer_stock(standalone,["missing-car"]) and not session.set_marker_dealer_stock(standalone,[stock_id,stock_id]))
	check("custom_dealers_exclude_morrow_defaults",session.dealership_list().size()==1)
	check("marker_stock_undo_restores_previous_state",session.undo() and not session.marker_at_id(standalone).properties.has("dealer_inventory"))
	var starter:=marker("garage-starter","garage",{"garage_default":true,"garage_required_level":1,"garage_requires_purchase":false})
	var paid:=marker("garage-paid","garage",{"garage_required_level":3,"garage_requires_purchase":true,"garage_price":25000})
	var buyer:=Economy.new(false)
	check("starter_is_free_and_accessible",MarkerRules.valid(starter) and buyer.garage_status("map-a",starter)=="owned" and buyer.purchase_garage("map-a",starter)=="owned" and buyer.balance==Economy.STARTING_CASH)
	check("second_default_rejected",not MarkerRules.valid_links([starter,marker("garage-other","garage",starter.properties)],[],[]))
	check("level_gate_blocks_purchase_without_debit",buyer.purchase_garage("map-a",paid)=="level_locked" and buyer.balance==Economy.STARTING_CASH)
	paid.properties.garage_required_level=1
	buyer.balance=20000
	check("garage_insufficient_funds",buyer.purchase_garage("map-a",paid)=="insufficient_funds" and buyer.balance==20000)
	buyer.balance=30000
	check("garage_purchase_unlocks_and_debits_once",buyer.purchase_garage("map-a",paid)=="purchased" and buyer.balance==5000 and MarkerRules.unlocked(paid,buyer,"map-a"))
	check("garage_purchase_is_map_scoped_and_idempotent",buyer.purchase_garage("map-a",paid)=="owned" and buyer.balance==5000 and not MarkerRules.unlocked(paid,buyer,"map-b"))
	paid.properties.garage_tier="headquarters"
	check("garage_tier_discount_only_for_owned_property",buyer.garage_crew_discount("map-a",paid)==20 and buyer.garage_crew_discount("map-b",paid)==0)
	check("preferred_spawn_requires_access_and_is_map_scoped",buyer.set_preferred_garage("map-a",paid) and not buyer.set_preferred_garage("map-b",paid) and buyer.preferred_garage("map-a",[starter,paid]).id==paid.id and buyer.preferred_garage("map-b",[starter,paid]).id==starter.id)
	var profile:=ConfigFile.new()
	profile.set_value("properties","owned_garages",buyer.owned_garages.keys())
	var reloaded:=Economy.new(false)
	reloaded._load_garages(profile)
	check("garage_ownership_save_format_round_trips",reloaded.owns_garage("map-a","garage-paid") and not reloaded.owns_garage("map-b","garage-paid"))
	var first_session:=Session.new()
	first_session.doc=session.doc.duplicate(true)
	first_session.doc.markers=first_session.doc.markers.filter(func(m: Dictionary):return str(m.type)!="garage")
	var first_garage:=first_session.add_marker(Vector2(350,350),"garage")
	check("first_authored_garage_defaults_to_starter",not first_garage.is_empty() and bool(first_session.marker_at_id(first_garage).properties.garage_default) and not bool(first_session.marker_at_id(first_garage).properties.garage_requires_purchase))
	check("garage_invalid_price_and_level_rejected",not MarkerRules.valid(marker("bad","garage",{"garage_price":0,"garage_requires_purchase":true})) and not MarkerRules.valid(marker("bad2","garage",{"garage_required_level":101})))
	var garage_id:=session.add_marker(Vector2(350,350),"garage")
	check("new_garage_is_configurable_and_undoable",not garage_id.is_empty() and bool(session.marker_at_id(garage_id).properties.garage_requires_purchase) and session.undo() and session.marker_at_id(garage_id).is_empty())
	var race_copy: Dictionary=session.duplicate_event("race-1")
	check("race_duplicate_preserves_route_and_has_new_id",not race_copy.is_empty() and race_copy.id!="race-1" and session.race_at_id(str(race_copy.id)).points==session.race_at_id("race-1").points)
	if not race_copy.is_empty():session.undo()
	var job: Dictionary=session.create_event_contract("robbery",Vector2(200,200),Vector2(400,200),Vector2(300,400))
	if not job.is_empty():
		var original: Dictionary=session.marker_at_id(str(job.id)).properties.offers[0]
		var before_copy:=JSON.stringify(session.doc)
		var copied: Dictionary=session.duplicate_event(str(job.id),str(job.offer_id))
		var offers: Array=session.marker_at_id(str(job.id)).properties.offers
		check("contract_duplicate_copies_linked_objectives",not copied.is_empty() and offers.size()==2 and offers[1].id!=original.id and offers[1].destination_marker_id!=original.destination_marker_id and offers[1].robbery_marker_id!=original.robbery_marker_id)
		if not copied.is_empty():check("duplicate_contract_undo_is_atomic",session.undo() and JSON.stringify(session.doc)==before_copy)
	else:check("duplicate_contract_fixture",false)
	print("AUTHORED CAREER & MARKERS: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
