extends SceneTree
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
class Denied extends Wallet:
	func save()->bool:return false
var failed:=false
func check(ok:bool,label:String)->void:
	if not ok:
		failed=true
		printerr("FAIL ",label)
	else:print("PASS ",label)
func _initialize()->void:
	if OS.get_environment("STREETBOUND_WORKSHOP_TEST")!="isolated" or FileAccess.file_exists(Wallet.SAVE_PATH):
		quit(1)
		return
	var w:=Wallet.new()
	var end:={"required_player_level":60,"loot_min":4,"loot_max":4}
	var rank:=Loot.band(end)
	check(rank==4 and Loot.band({})==0 and not Loot.valid({"loot_min":4,"loot_max":2}) and not Loot.valid({"loot_quality":3}) and not Loot.valid({"class_rule":"current"}),"strict map controls")
	var misses:=0
	var tokens:Array[String]=[]
	for i in 200:
		var token:="test-contract-empty-%d"%i
		if Loot.draw(Loot.settings({}),token,0).is_empty():tokens.append(token)
		if tokens.size()==4:break
	for i in 3:
		var paid:=w.record_driving_contract(tokens[i],"test::dispatch","courier")
		if paid.parts.is_empty():misses+=1
	w=Wallet.new()
	check(misses==3 and w.workshop.misses==3,"drought survives restart")
	check(w.record_driving_contract(tokens[0],"test::dispatch","courier").result=="invalid_or_duplicate" and w.workshop.misses==3,"replay cannot spend protection")
	var fourth:=w.record_driving_contract(tokens[3],"test::dispatch","courier")
	check(fourth.parts.size()==1 and w.active_car_level()>=10 and w.can_install_part(w.active_id,fourth.part.item_uid)=="ready","fourth eligible job gives usable equipment")
	var old:=w.upgrade_inventory[0]
	for i in 2499:
		w.upgrade_inventory.append(Parts.make_item(old.template,"up-%d"%w.next_part_uid,"test"))
		w.next_part_uid+=1
	w.player_xp=300000
	var paid:=w.record_authored_race("endgame-test-receipt",125,end,"qa::endgame")
	check(paid.get("parts",[]).size()==4 and w.reserve.size()==4 and w.upgrade_inventory.size()==2500,"full inventory stores entire bundle")
	var wanted:=w.reserve.duplicate(true)
	w=Wallet.new()
	check(w.reserve==wanted and w.sell_spares(["up-2","up-3","up-4","up-5"])=="sold" and w.reserve.is_empty() and w.upgrade_inventory.slice(2496)==wanted,"persist and reclaim exact copies")
	var d:=Denied.new(false)
	d.workshop.misses=3
	check(d.record_driving_contract(tokens[3],"test::dispatch","courier").result=="save_failed" and d.workshop.misses==3 and d.next_part_uid==1 and d.workshop.training==0,"denied save restores drought and serial")
	var pilot:=Wallet.new(false)
	pilot.car_xp[pilot.active_id]=90000
	pilot.upgrade_inventory.append(Parts.make_item("engine-street-legendary","up-1","class-check"))
	pilot.next_part_uid=2
	var stock:=pilot.grade_for("stock")
	check(pilot.install_part(pilot.active_id,"up-1")=="installed" and pilot.grade_for("current")!=stock,"installed roll changes live class")
	var filters:={"recommended_grade":stock,"class_rule":"current"}
	check(pilot.record_authored_race("class-case-1",25,filters).result=="locked","tuned restriction rejects upgraded stock model")
	filters.class_rule="stock"
	check(pilot.record_authored_race("class-case-2",25,filters).result=="completed","stock restriction survives tuning")
	var online:=pilot.record_multiplayer_race("d".repeat(48),7,1,35000,"circuit",pilot.active_id,end)
	check(online.get("parts",[]).size()==4 and pilot.record_multiplayer_race("d".repeat(48),7,1,35000,"circuit",pilot.active_id,end).result=="already_claimed","one online bundle per result")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Wallet.SAVE_PATH))
	print("REDLINE RULES: ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)
