extends SceneTree
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
class Denied extends Wallet:
	func save() -> bool:return false
var failed:=0
func check(ok:bool,label:String) -> void:
	if not ok:
		failed+=1
		printerr("FAIL ",label)
	else:print("PASS ",label)

func _initialize() -> void:
	var path:=ProjectSettings.globalize_path(Wallet.SAVE_PATH)
	if FileAccess.file_exists(path) or OS.get_environment("STREETBOUND_WORKSHOP_TEST")!="isolated":
		printerr("Use a disposable, empty user profile")
		quit(1)
		return
	var old:=ConfigFile.new()
	var id:="engine-street-common"
	var raw:={"uid":"up-7","template":id,"roll_version":1,"roll_seed":82}
	old.set_value("economy","balance",48000)
	old.set_value("progression","player_xp",Progress.player_threshold(31))
	old.set_value("progression","car_xp",{Wallet.STARTER_ID:Progress.car_threshold(40)})
	old.set_value("upgrades","inventory",[raw,raw,{"uid":"up-8","template":id}])
	old.set_value("upgrades","loadouts",{Wallet.STARTER_ID:{"engine":"up-7"}})
	check(old.save(path)==OK,"legacy fixture written")
	var w:=Wallet.new()
	var previous:=Parts.resolve_item(raw)
	check(w.balance==48000 and w.upgrade_inventory.size()==2 and w.installed_templates(w.active_id)==[previous] and w.player_level()==31,"legacy currency, level, duplicate UID and equipped v1 roll")
	for i in 3:
		w.upgrade_inventory.append(Parts.make_item(id,"up-%d"%w.next_part_uid,"workshop-%d"%i))
		w.next_part_uid+=1
	check(w.toggle_favorite("up-8") and w.set_part_locked("up-9",true)=="locked","per-copy protection")
	for uid in ["up-7","up-8","up-9","up-10","up-987"]:
		check(w.sell_spares([uid,"up-10"])=="not_sellable" and w.balance==48000 and w.upgrade_inventory.size()==5,"reject whole batch "+uid)
	check(w.sell_spares(["up-10","up-11"])=="sold" and w.balance==49200,"sell two spares once")
	var bad:=Denied.new(false)
	bad.upgrade_inventory=[raw,{"uid":"up-13","template":id}]
	check(bad.sale_quote(["up-7","up-13"])==1200 and bad.sell_spares(["up-13"])=="save_failed" and bad.upgrade_inventory.size()==2 and bad.balance==Wallet.STARTING_CASH,"unique batch quote and transaction rollback")
	var bay:={"id":"marker-77","type":"garage","properties":{"garage_default":true}}
	check(w.improve_bay("test",bay)=="upgraded" and w.garage_crew_discount("test",bay)==5,"owned workshop upgrade")
	check(w.respray(2)=="painted" and w.respray(2)=="unchanged","paint charge idempotence")
	check(w.first_activity("escapes","2",2) and not w.first_activity("escapes","2",2) and not w.first_activity("escapes","x",5),"first clean escape once per heat")
	var token:="qa-workshop-contract-"
	for i in 64:
		if not Wallet.Loot.draw(Wallet.Loot.settings({},"courier"),token+str(i),0).is_empty():
			token+=str(i)
			break
	var reward:=w.record_driving_contract(token,"test::delivery","courier")
	check(reward.result=="completed" and reward.part.source=="courier" and reward.part.earned_level>=40,"typed job drop")
	var snapshot:=w.balance
	var r:=Wallet.new()
	check(r.workshop==w.workshop and r.balance==snapshot and r.upgrade_inventory==w.upgrade_inventory and r.installed_templates(r.active_id)==[previous],"restart preserves IDs, rolls, flags and services")
	check(r.record_driving_contract(token,"test::delivery","courier").result=="invalid_or_duplicate" and r.balance==snapshot,"restart blocks duplicate job")
	check(bad.record_driving_contract(token,"test::delivery","courier").result=="save_failed" and bad.upgrade_inventory.size()==2 and bad.workshop.jobs==0 and bad.driving_contract_claims.is_empty(),"failed job saves nothing")
	var row:=["up-7",id,1,82]
	check(Parts.valid_lobby([row]) and not Parts.valid_lobby([row,row]) and not Parts.valid_lobby([["up-1",id,3,7]]) and not Parts.valid_lobby([{"engine_power_kw":6000}]) and not Parts.valid_lobby([["up-1",id,1,-1]]) and not Parts.valid_lobby([["up-1","bm-chassis-heavy",2,8]]) and not Parts.valid_lobby([["up-1",id,0,5]]),"online tuple constraints")
	var c:=Catalog.make_configuration(Catalog.find_by_id(Wallet.STARTER_ID))
	var score:=Parts.rating(c)
	c.max_health_points+=250
	c.cargo_capacity_kg+=100
	check(Parts.rating(c)==score,"cargo and armor do not raise road class")
	var spec:=r.lobby_items(r.active_id)
	Parts.apply_to_config(c,Parts.spec_parts(spec))
	check(spec==[row] and Parts.spec_parts(spec)==[previous] and Parts.rating(c).score>score.score,"lobby spec changes actual dyno")
	var future:=ConfigFile.new()
	future.set_value("workshop","version",3)
	future.set_value("workshop","future_field","preserve")
	check(future.save(path)==OK,"future fixture")
	var digest:=FileAccess.get_sha256(path)
	var guarded:=Wallet.new()
	check(not guarded.save() and FileAccess.get_sha256(path)==digest and not FileAccess.file_exists(path+".writing"),"future format is not overwritten")
	DirAccess.remove_absolute(path)
	stress_persistent_career()
	print("WORKSHOP: ","PASS" if failed==0 else "FAIL")
	quit(0 if failed==0 else 1)

## Mixed real settlements, random reward rolls and actual optimistic storage
## conflicts throughout a fresh career. Never mutate earned roll definitions.
func stress_persistent_career()->void:
	var w:=Wallet.new()
	var rng:=RandomNumberGenerator.new()
	rng.seed=1847
	var all_drops:Dictionary={}
	var payout_ok:=true
	var reopen_ok:=true
	var repeat_ok:=true
	var roll_ok:=true
	var current_id:=w.active_id
	for i in 32:
		var key:="career-stress-%03d"%i
		var elapsed:=rng.randf_range(10.0,60.0)
		var is_race:=i%2==0
		var cash:=w.balance
		var reward:=w.record_completed_race(key,elapsed) if is_race else w.record_driving_contract(key,"qa::courier","courier")
		payout_ok=payout_ok and reward.get("result","")=="completed" and w.balance==cash+int(reward.get("cash",0))
		for item in reward.get("parts",[]):
			var uid:=str(item.get("item_uid",""))
			roll_ok=roll_ok and not uid.is_empty() and not all_drops.has(uid)
			all_drops[uid]=true
		if i%4==3:
			var other:=Wallet.new()
			reopen_ok=reopen_ok and w.balance==other.balance and w.player_xp==other.player_xp and w.car_xp==other.car_xp and w.upgrade_inventory==other.upgrade_inventory and w.next_part_uid==other.next_part_uid
			w=other
		var duplicate:=w.record_completed_race(key,elapsed) if is_race else w.record_driving_contract(key,"qa::courier","courier")
		repeat_ok=repeat_ok and duplicate.result=="invalid_or_duplicate" and w.balance==cash+int(reward.get("cash",0))
	check(payout_ok and repeat_ok and reopen_ok and roll_ok and all_drops.size()>0,"32 mixed seeded settlements with unique rolls, duplicate rejection and eight actual reopens (%d earned; payout=%s replay=%s reopen=%s rolls=%s)"%[all_drops.size(),payout_ok,repeat_ok,reopen_ok,roll_ok])
	var snapshot:=w.upgrade_inventory.duplicate(true)
	var old_revision:=w._revision
	var balance:=w.balance
	var profile_hash:=FileAccess.get_sha256(Wallet.SAVE_PATH)
	w._revision="stale-mixed-career"
	var bad:=w.record_completed_race("career-stress-retry",12.4)
	check(bad.result=="save_failed" and w.balance==balance and w.upgrade_inventory==snapshot and FileAccess.get_sha256(Wallet.SAVE_PATH)==profile_hash,"real storage race leaves earned parts and balance unchanged")
	w._revision=old_revision
	var retry:=w.record_completed_race("career-stress-retry",12.4)
	check(retry.result=="completed" and w.balance==balance+retry.cash,"successful retry after conflict settles exactly once")
	var installed:=""
	for item in w.upgrade_inventory:
		if w.can_install_part(current_id,str(item.uid))=="ready":
			installed=str(item.uid)
			break
	check(not installed.is_empty() and w.install_part(current_id,installed)=="installed","install earned compatible rolled part")
	if not installed.is_empty():
		var sale_cash:=w.balance
		var roll:=w.get_upgrade_item(installed).duplicate(true)
		check(w.sell_parts([installed])=="not_sellable" and w.balance==sale_cash and w.get_upgrade_item(installed)==roll,"earned equipped roll cannot accidentally be sold")
		var other:=Wallet.new()
		check(other.equipped_by(installed)==current_id and other.get_upgrade_item(installed)==roll,"equipped roll survives durable reload")
