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
	print("WORKSHOP: ","PASS" if failed==0 else "FAIL")
	quit(0 if failed==0 else 1)
