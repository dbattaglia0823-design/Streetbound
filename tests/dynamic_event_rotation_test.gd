extends SceneTree
## Deterministic lifecycle in the exact authored map; no wall-time wait or
## mutation of the active world selection. Real gameplay and ENet tests
## separately exercise the authority directors and the actual wallet.
const Director=preload("res://scripts/world/dynamic_events.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
class Claims extends RefCounted:
	var latest:=-1
	var ids: Array[String]=[]
	func has_dynamic_event_claim(id:String)->bool:
		return int(id.get_slice(":",1))<=latest
	func reserve_dynamic_event(id:String)->bool:
		if has_dynamic_event_claim(id):return false
		latest=int(id.get_slice(":",1))
		ids.append(id)
		return true
var failures:=0
var clock: Array[int]=[0,0]
func _initialize()->void:call_deferred("run")
func check(label:String,valid:bool)->void:
	print("%s %s"%["PASS" if valid else "FAIL",label])
	if not valid:failures+=1
func new_director(data:Dictionary,claims:Claims,authority:bool)->Node:
	var director:=Node.new()
	director.set_script(Director)
	director.configure(data,claims,authority)
	root.add_child(director)
	check("isolated_test_clock",director.set_test_clock(func()->Array:return clock))
	return director
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	var identity_before:=FileAccess.get_sha256("res://worlds/active-world.json")
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(candidate.archive)))
	var wallet:=Claims.new()
	var host:=new_director(data,wallet,true)
	var guest:=new_director(data,Claims.new(),false)
	var testing: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"))
	var testing_director:=new_director(testing,Claims.new(),true)
	check("testing_default_has_exact_robbery_dynamic_event",testing_director.enabled and testing_director._race_keys.is_empty() and testing_director._robbery_keys.size()==1 and testing_director.catalog.has("robbery|marker-13/job_1/marker-6"))
	var testing_event:Dictionary=testing_director._candidate_for_slot(1000001)
	check("testing_dynamic_site_base_and_bonus_heat",testing_event.site_id=="marker-6" and testing_event.base_heat==2 and testing_event.heat==4)
	var foreign:=testing.duplicate();foreign.editor_world_id="unconfigured.world.json"
	var disabled:=new_director(foreign,Claims.new(),true)
	check("unconfigured_draft_identity_has_no_dynamic_events",not disabled.enabled and disabled.catalog.is_empty() and disabled.snapshot().is_empty())
	check("canonical_Haven_catalog",host.enabled and host._race_keys.size()==3 and host._robbery_keys.size()==7 and host.catalog.size()==10)
	var full_map:=data.duplicate()
	full_map["editor_published_world"]=false
	var draft:=new_director(full_map,wallet,true)
	check("unpublished_draft_does_not_enable_dynamic",not draft.enabled)
	var start:=1000000
	var observed: Dictionary={}
	for slot in range(start,start+128):
		var item:Dictionary=host._candidate_for_slot(slot)
		observed[item.target_id]=true
		check("bounded_windows_%d"%slot,host._window_seconds(slot)>=180 and host._window_seconds(slot)<=300)
	check("all_authored_targets_appear_7_robbery_3_race",observed.size()==10)
	var slot:=start
	clock.assign([slot*host.slot_seconds*1000+1000,1000])
	var row:Dictionary=host.snapshot()
	check("race_at_slot_open",row.kind=="race" and row.state=="available" and row.heat==mini(5,int(row.base_heat)+2) and row.remaining_ms>0)
	check("available_matches_canonical_target",host.active_for("race",str(row.target_id)).id==row.id)
	check("reject_forged_target_and_id",not host.claim("fake","race",str(row.target_id)) and not host.claim(str(row.id),"race","race-forged"))
	check("guest_accepts_authority_snapshot",guest.apply_snapshot(row) and guest.snapshot().target_id==row.target_id and not guest.claim(str(row.id),"race",str(row.target_id)))
	var forged:=row.duplicate(true);forged.target_id="race-forged"
	check("guest_rejects_noncanonical_snapshot",not guest.apply_snapshot(forged))
	check("claim_once",host.claim(str(row.id),"race",str(row.target_id)) and not host.claim(str(row.id),"race",str(row.target_id)) and wallet.ids.size()==1)
	var claimed:Dictionary=host.snapshot()
	check("claim_synchronized",claimed.state=="claimed" and guest.apply_snapshot(claimed) and not guest.apply_snapshot(row))
	clock.assign([slot*host.slot_seconds*1000+host._window_seconds(slot)*1000+1000,host._window_seconds(slot)*1000+1000])
	check("frozen_claim_survives_expiry",host.snapshot().state=="claimed" and host.snapshot().remaining_ms==0)
	check("wrong_completion_cannot_consume",not host.complete("wrong") and host.snapshot().id==row.id)
	check("completion_consumes_rotation",host.complete(str(row.id)) and host.snapshot().is_empty() and guest.apply_snapshot({}) and not guest.apply_snapshot(row))
	var same_slot:=new_director(data,wallet,true)
	check("reload_cannot_reopen_consumed_slot",same_slot.snapshot().is_empty())
	# A fresh authentic robbery shows contact entrance, exact linked site,
	# then disappears if missed without claiming or rewarding anything.
	slot+=1
	clock.assign([slot*host.slot_seconds*1000+1000,1000])
	row=host.snapshot()
	check("next_robbery_contact_and_pinned_site",row.kind=="robbery" and not row.contact_id.is_empty() and not row.offer_id.is_empty() and not row.site_id.is_empty() and row.target_id==Director.robbery_key(row.contact_id,row.offer_id,row.site_id) and row.position_m!=row.target_position_m and row.heat>=3 and row.heat<=5)
	check("offer_snapshot_matches_contact",host.active_robbery_for_offer(row.contact_id,row.offer_id).id==row.id and host.active_robbery_for_offer("wrong",row.offer_id).is_empty())
	clock.assign([slot*host.slot_seconds*1000+host._window_seconds(slot)*1000+1000,host._window_seconds(slot)*1000+1000])
	check("missed_window_expired_claim_denied",host.snapshot().is_empty() and not host.claim(row.id,"robbery",row.target_id) and wallet.ids.size()==1)
	clock.assign([(slot+1)*host.slot_seconds*1000+1000,1000])
	var later:Dictionary=host.snapshot()
	check("fresh_next_window",not later.is_empty() and later.id!=row.id)
	if not later.is_empty():
		check("cancel_consumes_no_reroll",host.claim(later.id,later.kind,later.target_id) and host.cancel(later.id) and host.snapshot().is_empty())
		var restarted:=new_director(data,wallet,true)
		check("reloaded_during_active_window_cannot_reroll",restarted.snapshot().is_empty())
	check("active_map_bytes_unchanged",FileAccess.get_sha256("res://worlds/active-world.json")==identity_before)
	print("DYNAMIC EVENT ROTATION: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
