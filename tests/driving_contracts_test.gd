extends SceneTree
const ChallengeSolver=preload("res://tests/robbery_challenge_solver.gd")
## Fixed gameplay rewards, authored marker links and anti-duplicate payouts.
const Contracts = preload("res://scripts/world/driving_contract_rules.gd")
const MarkerRules = preload("res://scripts/world/authored_marker_rules.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Session = preload("res://scripts/dev/native_map_edit_session.gd")
const ContractRuntime = preload("res://scripts/world/driving_contracts.gd")
const MarkerRuntime = preload("res://scripts/world/authored_map_markers.gd")
const PoliceRuntime = preload("res://scripts/world/police_pursuit.gd")
const PlayerScene = preload("res://scenes/vehicle.tscn")
const ContactEditor = preload("res://scripts/dev/native_contract_contact_editor.gd")
const ContactVisual = preload("res://scripts/world/contract_contact_visual.gd")

class PoliceStub extends Node2D:
	signal busted(reason: String)
	var wanted_level := 0
	var bust_timer := 0.0
	func start_pursuit(level: int) -> bool:
		wanted_level=level
		return true
var failures: Array[String] = []

# Test-only authoring fixture for all game-owned reward tiers, with explicit
# generic locations. No registration or retired geography is consumed.
func robbery_board_fixture() -> Array[Dictionary]:
	var board: Array[Dictionary]=[]
	var offers: Array[Dictionary]=[]
	var dropoff_id:="marker-fixture-dropoff"
	for i in Contracts.ROBBERY_ORDER.size():
		var tier: String=Contracts.ROBBERY_ORDER[i]
		var target_id: String="marker-fixture-"+tier
		board.append({"id":target_id,"type":"robbery_target","name":"Fixture target "+tier,"x":330.0+i*120.0,"y":400.0,"rotation":0.0,"properties":{}})
		offers.append(Contracts.make_robbery_offer(tier,target_id,dropoff_id))
	board.append({"id":dropoff_id,"type":"contract_dropoff","name":"Fixture delivery","x":900.0,"y":900.0,"rotation":0.0,"properties":{}})
	board.append({"id":"marker-fixture-contact","type":"contract_contact","name":"Fixture contact","x":50.0,"y":50.0,"rotation":0.0,"properties":{"contact_style":"street","radius_m":16.0,"offers":offers}})
	return board

func _initialize() -> void:
	call_deferred("run")

func check(name: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL",name])
	if not ok:
		failures.append(name)

func marker(id: String, kind: String, x: float, y: float, props: Dictionary = {}) -> Dictionary:
	return {"id":id,"name":id,"type":kind,"x":x,"y":y,
		"rotation":0.0,"properties":props}

func run() -> void:
	var source := marker("marker-2","contract",100.0,100.0,
		{"contract_kind":"getaway","destination_marker_id":"marker-3"})
	var destination := marker("marker-3","contract_dropoff",350.0,100.0)
	check("valid_getaway_source_destination", Contracts.valid_link(source,destination))
	check("getaway_requires_two_wanted_stars",Contracts.wanted_level("getaway")==2)
	check("courier_is_legal",Contracts.wanted_level("courier")==0)
	check("smuggling_requires_police",Contracts.wanted_level("smuggling")==1)
	check("invalid_kind_rejected",not Contracts.valid_kind("on_foot"))
	check("arrival_requires_slow_car",Contracts.arrived(10.0,0.1)
		and not Contracts.arrived(10.0,5.0)
		and not Contracts.arrived(25.0,0.1))
	var close := marker("marker-3","contract_dropoff",130.0,100.0)
	check("short_delivery_valid",Contracts.valid_link(source,close))
	var wrong_kind := marker("marker-3","garage",350.0,100.0)
	check("contract_must_target_dropoff",not Contracts.valid_link(source,wrong_kind))
	check("valid_authoring_links",MarkerRules.valid_links([source,destination],[],[]))
	check("missing_link_rejected",not MarkerRules.valid_links([source],[],[]))
	check("wrong_destination_kind_rejected",not MarkerRules.valid_links([source,wrong_kind],[],[]))
	var corrupted := source.duplicate(true)
	corrupted.properties.contract_kind="walk"
	check("invalid_authored_contract_kind_rejected",not MarkerRules.valid(corrupted))
	var draft := source.duplicate(true)
	draft.properties.erase("destination_marker_id")
	check("incomplete_marker_allowed_until_linked",MarkerRules.valid_links([draft,destination],[],[]))

	var economy := Ownership.new(false)
	var balance_before: int = economy.balance
	var rep_before: int = economy.underground_reputation
	var payout: Dictionary = economy.record_driving_contract(
		"contract-test-run-0001","test-world::marker-2","getaway")
	check("fixed_game_owned_rewards",payout.get("result","")=="completed" and
		economy.balance==balance_before+1350 and
		economy.player_xp==290 and
		economy.underground_reputation==rep_before+5)
	check("contract_records_per_world",int(economy.completed_driving_contracts.get(
		"test-world::marker-2",0))==1)
	var before_duplicate: int = economy.balance
	check("cannot_double_claim_run",economy.record_driving_contract(
		"contract-test-run-0001","test-world::marker-2","getaway").get("result","")=="invalid_or_duplicate"
		and economy.balance==before_duplicate)
	check("invalid_reward_kind_rejected",economy.record_driving_contract(
		"contract-test-run-0002","test-world::marker-2","arbitrary").get("result","")=="invalid_or_duplicate"
		and economy.balance==before_duplicate)
	var courier: Dictionary = economy.record_driving_contract(
		"contract-test-run-0003","test-world::marker-2","courier")
	check("courier_pays_without_criminal_reputation",courier.get("result","")=="completed"
		and int(courier.get("underground_rep",-1))==0 and economy.underground_reputation==rep_before+5)
	check("repeat_contract_safely_counts",int(economy.completed_driving_contracts.get(
		"test-world::marker-2",0))==2)
	check("cross_map_counts_independent",int(economy.completed_driving_contracts.get(
		"another-world::marker-2",0))==0)

	# Phase-four ranks are derived from saved reputation, never separately persisted.
	check("career_rank_boundaries", Contracts.rank_name(0)=="Unknown" and Contracts.rank_name(4)=="Unknown" and Contracts.rank_name(5)=="Street Prospect" and Contracts.rank_name(24)=="Street Prospect" and Contracts.rank_name(25)=="Wheelman" and Contracts.rank_name(60)=="Professional" and Contracts.rank_name(120)=="Veteran" and Contracts.rank_name(250)=="Mastermind" and Contracts.rank_name(500)=="Underground Legend")
	var rank_state := Contracts.career_state(40)
	check("rank_progress_uses_current_rank_interval", int(rank_state.remaining)==20 and is_equal_approx(float(rank_state.progress),15.0/35.0))
	check("max_rank_has_no_remaining_requirement", bool(Contracts.career_state(100000).max_rank) and int(Contracts.career_state(100000).remaining)==0)
	check("future_access_gates_and_unknown_keys", not Contracts.has_career_access("entry_crew",24) and Contracts.has_career_access("entry_crew",25) and not Contracts.has_career_access("elite_crew",499) and Contracts.has_career_access("elite_crew",500) and not Contracts.has_career_access("invalid",100000))
	check("promotion_only_on_rank_boundary", Contracts.promotion_text(4,5).contains("STREET PROSPECT") and Contracts.promotion_text(5,24)=="" and Contracts.promotion_text(25,250).contains("MASTERMIND"))
	var unlocks := Contracts.robbery_unlocks(60)
	check("career_unlocks_match_robbery_profiles", unlocks.size()==5 and bool(unlocks[2].eligible) and not bool(unlocks[3].eligible) and int(unlocks[3].remaining)==60)

	var crew_economy := Ownership.new(false)
	crew_economy.balance=100000
	check("crew_hire_requires_reputation",crew_economy.hire_crew("rookie")=="rep_locked")
	crew_economy.underground_reputation=120
	check("crew_hire_canonical_fee",crew_economy.hire_crew("technician")=="hired" and crew_economy.balance==96000)
	check("crew_cannot_hire_twice",crew_economy.hire_crew("technician")=="already_hired" and crew_economy.balance==96000)
	check("crew_elite_gate",crew_economy.hire_crew("elite")=="rep_locked")
	check("crew_assignment_persistent_order",crew_economy.toggle_preferred_crew("technician")=="assigned" and crew_economy.hire_crew("specialist")=="hired" and crew_economy.toggle_preferred_crew("specialist")=="assigned")
	var crew_offer := Contracts.make_robbery_offer("jewelry","target","dropoff")
	var starter_offer := Contracts.make_robbery_offer("convenience","target","dropoff")
	check("crew_assignment_respects_seats",crew_economy.crew_for_offer(starter_offer)==["technician"] and crew_economy.crew_for_offer(crew_offer)==["technician","specialist"])
	var crew_quote := crew_economy.quote_crew(crew_offer,["technician","specialist"])
	check("crew_quote_net_and_hold",int(crew_quote.gross)==28000 and int(crew_quote.cut)==3360 and int(crew_quote.cash)==24640 and is_equal_approx(float(crew_quote.hold_factor),0.88))
	check("crew_duplicate_rejected",crew_economy.record_driving_contract("crew-duplicate-001","test::crew","robbery",crew_offer,["technician","technician"]).result=="invalid_crew")
	check("crew_over_seat_rejected",crew_economy.record_driving_contract("crew-over-seat-001","test::crew","robbery",starter_offer,["technician","specialist"]).result=="invalid_crew")
	var crew_before := crew_economy.balance
	var crew_paid := crew_economy.record_driving_contract("crew-complete-0001","test::crew","robbery",crew_offer,["technician","specialist"])
	check("crew_atomic_net_and_xp",crew_paid.result=="completed" and crew_economy.balance==crew_before+24640 and int(crew_economy.hired_crew["technician"])==25 and int(crew_economy.hired_crew["specialist"])==25)
	check("crew_no_duplicate_xp",crew_economy.record_driving_contract("crew-complete-0001","test::crew","robbery",crew_offer,["technician","specialist"]).result=="invalid_or_duplicate" and int(crew_economy.hired_crew["technician"])==25)
	check("crew_level_caps",Contracts.crew_level(0)==1 and Contracts.crew_level(100)==2 and Contracts.crew_level(999)==5)

	# Deterministic phase-seven rotation and persisted location reservation.
	var rotation_offer := Contracts.make_robbery_offer("pawn","marker-test-pawn","dropoff")
	var rotation_start := 1800
	check("starter_stays_in_rotation",bool(Contracts.rotation_state(starter_offer,rotation_start+1200).available))
	check("pawn_rotation_open_then_closed_then_open",bool(Contracts.rotation_state(rotation_offer,rotation_start).available) and not bool(Contracts.rotation_state(rotation_offer,rotation_start+600).available) and bool(Contracts.rotation_state(rotation_offer,rotation_start+1200).available))
	check("rotation_boundary_exact",int(Contracts.rotation_state(rotation_offer,rotation_start+599).seconds)==1 and int(Contracts.rotation_state(rotation_offer,rotation_start+600).seconds)==600)
	var rotation_economy := Ownership.new(false)
	var location_offer := Contracts.make_robbery_offer("convenience","marker-test-shop","dropoff")
	check("reserve_location_once",rotation_economy.reserve_robbery_location("test",location_offer,rotation_start)=="ready")
	var max_location := Contracts.with_robbery_risk(location_offer,"maximum")
	check("risk_variants_share_same_location_cooldown",rotation_economy.reserve_robbery_location("test",max_location,rotation_start+1)=="unavailable" and int(rotation_economy.robbery_availability("test",max_location,rotation_start+1).cooldown)==359)
	check("world_locations_are_independent",bool(rotation_economy.robbery_availability("other",max_location,rotation_start+1).available))
	check("location_available_at_exact_expiry",bool(rotation_economy.robbery_availability("test",location_offer,rotation_start+360).available))
	check("rotation_rejects_reservation",rotation_economy.reserve_robbery_location("test",rotation_offer,rotation_start+600)=="unavailable")
	var saved_rotation := ConfigFile.new()
	saved_rotation.set_value("contracts","robbery_cooldowns",rotation_economy.robbery_cooldowns.duplicate())
	var reopened := Ownership.new(false)
	reopened._load_robbery_cooldowns(saved_rotation,rotation_start+10)
	check("saved_cooldown_survives_reload",int(reopened.robbery_availability("test",location_offer,rotation_start+10).cooldown)==350)
	reopened._load_robbery_cooldowns(saved_rotation,rotation_start+360)
	check("expired_saved_cooldowns_discarded",reopened.robbery_cooldowns.is_empty())
	check("legacy_jobs_without_robbery_target_have_no_cooldown",rotation_economy.reserve_robbery_location("test",{},rotation_start)=="ready" and bool(rotation_economy.robbery_availability("test",{},rotation_start).available))
	var custom_site:Dictionary={"kind":"robbery","robbery_marker_id":"marker-other"}
	check("authored_generic_robbery_site_has_persistent_cooldown",rotation_economy.reserve_robbery_location("test",custom_site,rotation_start)=="ready" and rotation_economy.reserve_robbery_location("test",custom_site,rotation_start+1)=="unavailable" and rotation_economy.robbery_availability("test",custom_site,rotation_start+360).available)
	var low:=Ownership.new(false)
	var low_offer:Dictionary={"kind":"robbery","cash":1750,"player_xp":315,"car_xp":210,"underground_rep":6,"robbery_marker_id":"marker-generic"}
	var low_result:=low.record_driving_contract("small-loot-qa-receipt","test::marker-other_job_1","robbery",low_offer,[],1,.0443)
	check("small_collection_earns_proportional_progress_and_one_part_no_training_skip",low_result.result=="completed" and int(low_result.cash)==77 and int(low_result.player_xp)==14 and int(low_result.car_xp)==9 and int(low_result.underground_rep)==1 and low_result.parts.size()==1 and low.workshop.training==0)
	var tiny:=low.record_driving_contract("tiny-zero-cash-qa-receipt","test::marker-other_job_2","robbery",low_offer,[],1,.00001)
	check("success_does_not_lose_guaranteed_part_due_to_cash_rounding",tiny.result=="completed" and tiny.cash==0 and tiny.parts.size()==1)

	# Stock phase-one robbery progression uses game-owned presets and actual
	# marker validation, not arbitrary increased map reward bounds.
	var board: Array[Dictionary] = robbery_board_fixture()
	check("fixture_robbery_board_links_validate", MarkerRules.valid_links(board,[],[]))
	var board_contact: Dictionary = board.back()
	var tiers: Array = board_contact.properties.offers
	check("five_stock_robbery_tiers", tiers.size()==5)
	var progression := Ownership.new(false)
	var first_tier: Dictionary = tiers[0]
	var last_tier: Dictionary = tiers[4]
	check("starter_robbery_locked_until_racing", progression.record_driving_contract("tier-locked-run-0001","fixture-world::starter","robbery",first_tier).get("result")=="locked")
	var race_reward: Dictionary = progression.record_completed_race("rep-race-run-0001",14.0)
	check("valid_race_earns_reputation", race_reward.get("underground_rep")==5 and progression.underground_reputation==5)
	check("saved_race_result_announces_promotion",str(race_reward.get("rank_up","")).contains("STREET PROSPECT") and str(progression.underground_career().rank)=="Street Prospect")
	progression.record_completed_race("rep-race-run-0001",14.0)
	check("duplicate_race_cannot_earn_more_rep", progression.underground_reputation==5)
	var actual_tier: Dictionary = progression.record_driving_contract("tier-starter-run-0002","fixture-world::starter","robbery",first_tier)
	check("starter_robbery_pays_after_unlock", actual_tier.get("cash")==2500 and progression.underground_reputation==13)
	check("bank_remains_locked", progression.record_driving_contract("tier-bank-run-0003","fixture-world::bank","robbery",last_tier).get("result")=="locked")
	progression.underground_reputation=250
	var bank: Dictionary = progression.record_driving_contract("tier-bank-run-0004","fixture-world::bank","robbery",last_tier)
	check("bank_pays_fixed_game_owned_reward", bank.get("cash")==120000 and Contracts.configured_wanted("robbery",last_tier)==5)
	var altered: Dictionary = last_tier.duplicate(true)
	altered["cash"]=999999
	check("tier_cannot_override_game_owned_rewards", not Contracts.valid_robbery_profile("robbery",altered) and progression.record_driving_contract("tier-bank-run-0005","fixture-world::bank","robbery",altered).get("result")=="invalid_reward")
	for i in tiers.size():
		var offer: Dictionary = tiers[i]
		check("robbery_tier_heat_%d" % i, Contracts.configured_wanted("robbery",offer)==i+1)
		if i>0:
			check("robbery_tier_rep_rises_%d" % i, Contracts.required_rep(offer)>Contracts.required_rep(tiers[i-1]))

	# Risk modes are game-owned. Existing standard payouts and unlocks remain.
	var jewel: Dictionary = tiers[2]
	var quick := Contracts.with_robbery_risk(jewel,"quick")
	var maximum := Contracts.with_robbery_risk(jewel,"maximum")
	check("risk_quick_rewards_and_heat", Contracts.configured_reward("robbery",quick).cash==15000 and Contracts.configured_wanted("robbery",quick)==2 and Contracts.configured_robbery_hold(quick)==8.0)
	check("risk_maximum_rewards_and_heat", Contracts.configured_reward("robbery",maximum).cash==36250 and Contracts.configured_wanted("robbery",maximum)==4 and Contracts.configured_robbery_hold(maximum)==18.0)
	check("risk_does_not_change_unlock", Contracts.required_rep(quick)==60 and Contracts.required_rep(maximum)==60)
	check("risk_invalid_enum_rejected", Contracts.with_robbery_risk(jewel,"arbitrary").is_empty() and not Contracts.valid_robbery_profile("robbery",{"robbery_tier":"jewelry","robbery_risk":"arbitrary"}))
	check("risk_not_allowed_on_legacy_job", not Contracts.valid_robbery_profile("courier",{"robbery_risk":"maximum"}))
	check("risk_caps_bank_reward_and_heat", Contracts.configured_reward("robbery",Contracts.with_robbery_risk(last_tier,"maximum")).cash==174000 and Contracts.configured_reward("robbery",Contracts.with_robbery_risk(last_tier,"maximum")).cash<=Contracts.MAX_PROFILE_CASH and Contracts.configured_wanted("robbery",Contracts.with_robbery_risk(last_tier,"maximum"))==5)
	check("risk_checkpoints_require_real_progress", Contracts.completed_lower_risk(maximum,7.9)=="" and Contracts.completed_lower_risk(maximum,8.0)=="quick" and Contracts.completed_lower_risk(maximum,12.0)=="standard" and Contracts.completed_lower_risk(quick,100.0)=="")
	var risk_rejected: Dictionary = maximum.duplicate(true)
	risk_rejected["cash"]=999999
	check("risk_cannot_override_payout", progression.record_driving_contract("risk-forged-run-0001","fixture-world::jewelry","robbery",risk_rejected).get("result")=="invalid_reward")

	# A visible roadside person has multiple individually configured jobs.
	var robbery_offer: Dictionary = {"id":"job_1","title":"Harbor Bank Pickup",
		"kind":"robbery","difficulty":"pro","destination_marker_id":"marker-12",
		"robbery_marker_id":"marker-11","cash":4000,"player_xp":650,
		"car_xp":420,"underground_rep":12,"wanted_level":3,
		"time_limit_seconds":540,"required_player_level":1,
		"required_underground_rep":0,"repeatable":false}
	var pool_offer:=robbery_offer.duplicate(true)
	pool_offer.robbery_marker_ids=["marker-11","marker-13"]
	check("robbery_location_pool_preserves_legacy_id",Contracts.robbery_target_ids(pool_offer)==["marker-11","marker-13"])
	var selected_pool:=Contracts.with_robbery_target(pool_offer,"marker-13")
	check("robbery_pool_resolves_one_site_without_mutating_offer",selected_pool.robbery_marker_id=="marker-13" and not selected_pool.has("robbery_marker_ids") and pool_offer.robbery_marker_id=="marker-11")
	check("robbery_pool_rejects_unknown_or_duplicate_targets",Contracts.with_robbery_target(pool_offer,"marker-99").is_empty() and Contracts.robbery_target_ids({"robbery_marker_ids":["marker-11","marker-11"]}).is_empty())
	var courier_offer: Dictionary = {"id":"job_2","title":"Safe Parcel Delivery",
		"kind":"courier","difficulty":"rookie","destination_marker_id":"marker-12",
		"repeatable":true}
	var contact := marker("marker-10","contract_contact",100.0,100.0,
		{"contact_style":"business","description":"Dispatch agent",
		 "offers":[robbery_offer,courier_offer]})
	var robbery_site := marker("marker-11","robbery_target",320.0,200.0)
	var contact_dropoff := marker("marker-12","contract_dropoff",550.0,350.0)
	var contact_markers: Array=[contact,robbery_site,contact_dropoff]
	var by_id := {"marker-10":contact,"marker-11":robbery_site,
		"marker-12":contact_dropoff}
	check("npc_contact_multiple_offers_validate",Contracts.valid_contact(contact,by_id)
		and MarkerRules.valid_links(contact_markers,[],[]))
	var bad_offer: Dictionary=robbery_offer.duplicate(true)
	bad_offer.robbery_marker_id="marker-404"
	check("robbery_requires_real_location",not Contracts.valid_offer(bad_offer,contact,by_id))
	bad_offer=robbery_offer.duplicate(true)
	bad_offer.cash=999999
	check("payout_above_cap_rejected",not Contracts.valid_offer(bad_offer,contact,by_id))
	var duplicated: Dictionary=contact.duplicate(true)
	duplicated.properties.offers=[robbery_offer,robbery_offer]
	check("duplicate_job_ids_rejected",not Contracts.valid_contact(duplicated,by_id))
	var invalid_type: Dictionary=robbery_offer.duplicate(true)
	invalid_type.kind="on_foot"
	check("no_on_foot_job_type",not Contracts.valid_offer(invalid_type,contact,by_id))
	check("configured_reward_remains_bounded",int(Contracts.configured_reward("robbery",robbery_offer).cash)==4000)
	var custom_economy := Ownership.new(false)
	var first_custom := custom_economy.record_driving_contract(
		"person-job-test-run-001","world-a::marker-10_job_1","robbery",robbery_offer)
	check("configured_robbery_pays_and_gives_rep",
		first_custom.get("result","")=="completed" and
		custom_economy.balance==Ownership.STARTING_CASH+4000 and
		custom_economy.underground_reputation==12)
	check("one_shot_robbery_cannot_pay_twice",custom_economy.record_driving_contract(
		"person-job-test-run-002","world-a::marker-10_job_1","robbery",robbery_offer).get("result","")=="already_completed")
	bad_offer=robbery_offer.duplicate(true)
	bad_offer.cash=20000
	check("economy_rejects_untrusted_over_cap_rewards",
		custom_economy.record_driving_contract("person-job-test-run-003",
			"world-b::marker-10_job_1","robbery",bad_offer).get("result","")=="invalid_reward")

	# Real native-editor source validation and undo support for contract links.
	var session := Session.new()
	session.doc = {"format":"gdt.racing-world","version":2,"customMap":true,
		"name":"Contracts Test World","world":{"width":1000,"height":1000,"base":"grass"},
		"roads":[],"regions":[],"props":[],"markers":[source,destination],
		"assets":[],"races":[],"dealerships":[]}
	check("contract_editor_accepts_source",session._valid_source(session.doc))
	var contact_session:=Session.new()
	contact_session.doc=session.doc.duplicate(true)
	contact_session.doc.markers=contact_markers.duplicate(true)
	check("native_editor_accepts_contact_with_robbery",contact_session._valid_source(contact_session.doc))
	var changed_contact: Dictionary=contact.duplicate(true)
	changed_contact.properties.contact_style="street"
	check("native_editor_undo_restores_contact",contact_session.update_marker("marker-10",
		{"properties":changed_contact.properties}) and contact_session.undo() and
		str(contact_session.marker_at_id("marker-10").properties.contact_style)=="business")
	var editor: RefCounted=ContactEditor.new()
	var host:=Control.new()
	root.add_child(host)
	editor.call("build",host)
	editor.call("open_for",{"authoring":contact_session},contact)
	check("npc_contract_editor_loads_two_jobs",(editor.get("offers") as Array).size()==2)
	editor.call("_duplicate_job")
	var after_copy: Array=editor.get("offers").duplicate(true)
	check("duplicating_native_contract_assigns_new_id", after_copy.size()==3 and
		str(after_copy[1].get("id",""))!="job_1" and str(after_copy[0].get("id",""))=="job_1")
	editor.call("_move_job",1)
	var reordered: Array=editor.get("offers").duplicate(true)
	check("native_job_ordering_preserves_save_ids",str(reordered[2].get("id",""))==str(after_copy[1].get("id","")))
	editor.call("_apply_difficulty_preset")
	check("native_preset_keeps_current_job_identity",
		str((editor.get("offers") as Array)[2].get("id",""))==str(reordered[2].get("id","")))
	editor.call("_delete_job")
	var errors: Array=editor.call("validation_errors",contact,contact_markers)
	check("native_authoring_links_still_validate",errors.is_empty())
	check("robbery_wait_and_radius_have_valid_defaults",
		is_equal_approx(Contracts.configured_robbery_hold({}),7.0)
		and is_equal_approx(Contracts.configured_arrival_radius({}),12.0)
		and Contracts.arrived(20.0,0.0,22.0)
		and not Contracts.arrived(25.0,0.0,22.0))
	var custom_robbing: Dictionary=robbery_offer.duplicate(true)
	custom_robbing["robbery_hold_seconds"]=18
	custom_robbing["arrival_radius_m"]=22
	check("configurable_robbery_duration_and_stop_radius",
		Contracts.valid_offer(custom_robbing,contact,by_id)
		and Contracts.configured_robbery_hold(custom_robbing)==18.0
		and Contracts.configured_arrival_radius(custom_robbing)==22.0)
	var invalid_robbing: Dictionary=custom_robbing.duplicate(true)
	invalid_robbing["robbery_hold_seconds"]=99
	check("unsafe_wait_rejected",not Contracts.valid_offer(invalid_robbing,contact,by_id))
	var visual:=Node2D.new()
	visual.set_script(ContactVisual)
	root.add_child(visual)
	await process_frame
	check("roadside_person_visual_created",is_instance_valid(visual) and
		visual.get_script()!=null)
	visual.queue_free()
	host.queue_free()
	check("edit_undo_contract_type",session.update_marker("marker-2",
		{"properties":{"contract_kind":"smuggling","destination_marker_id":"marker-3"}})
		and str(session.marker_at_id("marker-2").properties.contract_kind)=="smuggling"
		and session.undo()
		and str(session.marker_at_id("marker-2").properties.contract_kind)=="getaway")
	# Execute the actual reward completion seam with an in-world car
	# rather than relying only on the pure rules.
	var vehicle: VehicleController2D = PlayerScene.instantiate()
	vehicle.external_input = true
	root.add_child(vehicle)
	await physics_frame
	var police: Node2D = Node2D.new()
	police.set_script(PoliceRuntime)
	var source_markers: Node2D = Node2D.new()
	source_markers.set_script(MarkerRuntime)
	source_markers.set("world_id","test-world")
	var runtime: Node2D = Node2D.new()
	runtime.set_script(ContractRuntime)
	runtime.set("player",vehicle)
	runtime.set("police",police)
	runtime.set("marker_source",source_markers)
	runtime.set("economy",economy)
	runtime.set("active",source.duplicate(true))
	runtime.set("destination",destination.duplicate(true))
	runtime.set("remaining_seconds",60.0)
	runtime.set("run_token","contract-runtime-completed-0005")
	runtime.set("started_car_id",str(economy.active_id))
	vehicle.position = Vector2(float(destination.x),float(destination.y))*20.0
	vehicle.linear_velocity = Vector2.ZERO
	var before_completion: int = economy.balance
	runtime.call("_physics_process",0.02)
	check("real_vehicle_dropoff_pays_once",economy.balance==before_completion+1350
		and (runtime.get("active") as Dictionary).is_empty())
	runtime.call("_physics_process",0.02)
	check("completed_job_cannot_pay_second_time",economy.balance==before_completion+1350)
	runtime.set("active",source.duplicate(true))
	runtime.set("destination",destination.duplicate(true))
	runtime.set("remaining_seconds",60.0)
	runtime.set("run_token","contract-runtime-busted-0006")
	runtime.set("started_car_id",str(economy.active_id))
	runtime.call("_on_police_busted","BOXED IN")
	var after_busted: int = economy.balance
	runtime.call("_physics_process",0.02)
	check("busted_job_cannot_pay",economy.balance==after_busted and
		(runtime.get("active") as Dictionary).is_empty())
	# Staged robbery requires waiting at the real target, evading police
	# and stopping at the final dropoff. No reward before those conditions.
	var test_officer: Node2D=PoliceStub.new()
	var staged: Node2D=Node2D.new()
	staged.set_script(ContractRuntime)
	staged.set("player",vehicle)
	staged.set("police",test_officer)
	staged.set("marker_source",source_markers)
	staged.set("economy",economy)
	var synthetic:=marker("marker-10_job_1","contract",100.0,100.0,
		{"contract_kind":"robbery","destination_marker_id":"marker-12",
		 "robbery_marker_id":"marker-11"})
	staged.set("active",synthetic.duplicate(true))
	staged.set("destination",contact_dropoff.duplicate(true))
	staged.set("robbery_target",robbery_site.duplicate(true))
	staged.set("offer_settings",robbery_offer.duplicate(true))
	staged.set("stage","robbery")
	staged.set("remaining_seconds",540.0)
	staged.set("run_token","person-robbery-stage-run-004")
	staged.set("started_car_id",str(economy.active_id))
	vehicle.position=Vector2(robbery_site.x,robbery_site.y)*20.0
	vehicle.linear_velocity=Vector2.ZERO
	root.add_child(staged)
	var balance_before_robbery:int=economy.balance
	staged.call("_physics_process",0.01)
	var legacy_popup=staged.get("robbery_popup")
	check("authored_robbery_opens_minigame_without_payout",is_instance_valid(legacy_popup) and economy.balance==balance_before_robbery and str(staged.get("stage"))=="minigame")
	var legacy_earned:=0
	if is_instance_valid(legacy_popup):
		check("legacy_generic_real_challenge_solved",ChallengeSolver.solve(legacy_popup.session))
		legacy_popup.session.collect(str(legacy_popup.session.stations[0].items[0].id))
		legacy_earned=legacy_popup.session.cash()
		legacy_popup.call("_finish")
	check("robbery_handoff_triggers_police",legacy_earned>0 and str(staged.get("stage"))=="delivery"
		and int(test_officer.get("wanted_level"))==3)
	vehicle.position=Vector2(contact_dropoff.x,contact_dropoff.y)*20.0
	staged.call("_physics_process",0.02)
	check("police_chase_blocks_robbery_payout",economy.balance==balance_before_robbery)
	test_officer.set("wanted_level",0)
	staged.call("_physics_process",0.02)
	check("evade_and_dropoff_completes_robbery",economy.balance==balance_before_robbery+legacy_earned
		and (staged.get("active") as Dictionary).is_empty())
	# Exercise a real in-game stage transition with a selected maximum mode.
	vehicle.config.seating_capacity=5
	vehicle.config.cargo_capacity_kg=300
	economy.underground_reputation=60
	staged.set("active",synthetic.duplicate(true))
	staged.set("destination",contact_dropoff.duplicate(true))
	staged.set("robbery_target",robbery_site.duplicate(true))
	staged.set("offer_settings",maximum.duplicate(true))
	staged.set("stage","robbery")
	staged.set("remaining_seconds",420.0)
	staged.set("run_token","risk-checkpoint-run-0001")
	staged.set("started_car_id",str(economy.active_id))
	vehicle.position=Vector2(robbery_site.x,robbery_site.y)*20.0
	vehicle.linear_velocity=Vector2.ZERO
	var before_risk: int = economy.balance
	check("vehicle_seating_and_available_kg_not_fixed_tier_payload",Contracts.robbery_payload(maximum)==Vector2i(2,162) and Contracts.capacity_reason(maximum,2,300)!="" and Contracts.capacity_reason(maximum,5,100)=="" and Contracts.capacity_reason(maximum,5,100,100)!="" and Contracts.capacity_reason(maximum,5,300)=="")
	check("no_payload_before_handoff", vehicle.mission_payload_mass_kg()==0.0)
	check("occupied_mission_cargo_fixture",vehicle.load_mission_payload(0,20.0))
	vehicle.position += Vector2(1000,0)
	staged.call("_physics_process",0.01)
	check("away_from_target_does_not_open_minigame",str(staged.get("stage"))=="robbery")
	vehicle.position=Vector2(robbery_site.x,robbery_site.y)*20.0
	staged.call("_physics_process",0.01)
	var popup=staged.get("robbery_popup")
	check("arriving_opens_minigame_without_paying",is_instance_valid(popup) and str(staged.get("stage"))=="minigame" and economy.balance==before_risk)
	check("solo_popup_uses_remaining_fitted_kg",is_instance_valid(popup) and popup.session.capacity==280)
	var earned: int=0
	var collected_weight:int=0
	if is_instance_valid(popup):
		check("risk_real_challenge_solved",ChallengeSolver.solve(popup.session))
		popup.session.collect(str(popup.session.stations[0].items[0].id))
		earned=popup.session.cash()
		collected_weight=popup.session.used()
		popup.call("_finish")
	check("partial_loot_starts_selected_risk_getaway",str(staged.get("stage"))=="delivery" and int(test_officer.get("wanted_level"))==4 and earned>0 and earned<36250)
	check("selected_risk_loads_exact_collected_kg",collected_weight>0 and vehicle.mission_cargo_kg==20.0+float(collected_weight) and vehicle.mission_passengers==2)
	vehicle.position=Vector2(contact_dropoff.x,contact_dropoff.y)*20.0
	staged.call("_physics_process",0.01)
	check("risk_job_does_not_pay_until_heat_cleared",economy.balance==before_risk)
	test_officer.set("wanted_level",0)
	staged.call("_physics_process",0.01)
	check("settlement_pays_exact_minigame_fraction",economy.balance==before_risk+earned)
	check("delivery_clears_payload", vehicle.mission_payload_mass_kg()==0.0)
	check("payload_load_does_not_mutate_stock_mass", vehicle.load_mission_payload(2,120.0) and is_equal_approx(vehicle.effective_mass_kg(),vehicle.config.mass_kg+270.0))
	var loaded_mass := vehicle.effective_mass_kg()
	var loads := VehicleController2D.axle_loads_n(vehicle.config,0.0,vehicle.mission_payload_mass_kg())
	check("loaded_axle_forces_match_physical_mass", is_equal_approx(loads.x+loads.y,loaded_mass*9.81))
	check("over_capacity_load_rejected", not vehicle.load_mission_payload(5,0.0) and not vehicle.load_mission_payload(1,301.0) and not vehicle.load_mission_payload(1,-1.0))
	vehicle.reset_vehicle()
	check("reset_clears_payload", vehicle.mission_payload_mass_kg()==0.0)
	staged.call("_physics_process",0.01)
	check("risk_settlement_cannot_pay_twice", economy.balance==before_risk+earned)
	staged.free()
	test_officer.free()
	runtime.free()
	source_markers.free()
	police.free()
	vehicle.queue_free()
	print("DRIVING CONTRACTS: %d failures" % failures.size())
	quit(1 if not failures.is_empty() else 0)
