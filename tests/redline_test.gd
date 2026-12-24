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
	verify_roster()
	var w:=Wallet.new()
	var end:={"required_player_level":60,"loot_min":4,"loot_max":4}
	var rank:=Loot.band(end)
	check(rank==4 and Loot.band({})==0 and not Loot.valid({"loot_min":4,"loot_max":2}) and not Loot.valid({"loot_quality":3}) and not Loot.valid({"class_rule":"current"}),"strict map controls")
	var tokens:Array[String]=[]
	var previous_seed_misses:=3
	w.workshop.misses=previous_seed_misses
	for i in 4:
		var token:="test-contract-guaranteed-%d"%i
		tokens.append(token)
		var paid:=w.record_driving_contract(token,"test::dispatch","courier")
		check(paid.result=="completed" and paid.parts.size()==1,"exactly one on eligible job %d"%i)
	w=Wallet.new()
	check(w.upgrade_inventory.size()==4 and w.workshop.misses==0,"guarantee persists and legacy misses retire")
	check(w.record_driving_contract(tokens[0],"test::dispatch","courier").result=="invalid_or_duplicate" and w.upgrade_inventory.size()==4,"replay cannot award another part")
	check(w.active_car_level()>=10,"fourth eligible job preserves starter training")
	for i in 60:
		check(w.record_completed_race("persisted-solo-%d"%i,15.0).parts.size()==1,"persisted solo part %d"%i)
	w=Wallet.new()
	check(w._claimed_races.size()==60 and w.record_completed_race("persisted-solo-0",15.0).result=="invalid_or_duplicate","reload retains more than 50 claims without replay")
	var old:=w.upgrade_inventory[0]
	for i in 2500-w.upgrade_inventory.size():
		w.upgrade_inventory.append(Parts.make_item(old.template,"up-%d"%w.next_part_uid,"test"))
		w.next_part_uid+=1
	w.player_xp=300000
	var paid:=w.record_authored_race("endgame-test-receipt",125,end,"qa::endgame")
	check(paid.get("parts",[]).size()==1 and w.reserve.size()==1 and w.upgrade_inventory.size()==2500,"full inventory stores exact single reward")
	var wanted:=w.reserve.duplicate(true)
	w=Wallet.new()
	check(w.reserve==wanted and w.sell_parts(["up-2"])=="sold" and w.reserve.is_empty() and w.upgrade_inventory.slice(2499)==wanted,"persist and reclaim exact copy")
	var d:=Denied.new(false)
	d.workshop.misses=3
	check(d.record_driving_contract(tokens[3],"test::dispatch","courier").result=="save_failed" and d.workshop.misses==3 and d.next_part_uid==1 and d.workshop.training==0,"denied save restores legacy state and serial")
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
	check(online.get("parts",[]).size()==1 and pilot.record_multiplayer_race("d".repeat(48),7,1,35000,"circuit",pilot.active_id,end).result=="already_claimed","one online part per result")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Wallet.SAVE_PATH))
	print("REDLINE RULES: ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)

# The transport may serialize slots in a different order than the garage.
# Rotate the templates over the catalog, including light vehicles at the
# mass floor, fixed accessories and both generations of seeded upgrades.
func verify_roster()->void:
	var seen:Dictionary={}
	var pools:Dictionary={}
	for part in Parts.all().values()+Parts.BLACK_MARKET.values():
		if not pools.has(part.slot):pools[part.slot]=[]
		pools[part.slot].append(part.id)
	var builds:=0
	var max_delta:=0.0
	var failures:=0
	var scores:=0
	var catalog:=Catalog.all()
	for n in catalog.size():
		var entry:Dictionary=catalog[n]
		for version in [0,1,2]:
			var rows:Array=[]
			var solo:Array[Dictionary]=[]
			for slot in Parts.all_slots():
				var key:String=pools[slot][n%pools[slot].size()]
				seen[key]=true
				var v:int=0 if Parts.is_black_market(Parts.get_part(key)) else version
				var code:int=0 if v==0 else (n+1)*70392
				var uid:="up-%d"%(rows.size()+1)
				rows.append([uid,key,v,code])
				solo.append(Parts.resolve_item({"uid":uid,"template":key,"roll_version":v,"roll_seed":code}))
			rows.sort_custom(func(a:Array,b:Array)->bool:return str(a[1])<str(b[1]))
			var guest:=Parts.spec_parts(rows)
			if guest!=solo:failures+=1
			var a:=Catalog.make_configuration(entry)
			var b:=Catalog.make_configuration(entry)
			Parts.apply_to_config(a,solo)
			Parts.apply_to_config(b,guest)
			for field in Parts.FIELD_LABELS.keys()+["tire_tread_style","tire_braking_bonus","audio_turbo_presence","audio_induction","audio_flutter"]:
				var x:Variant=a.get(field)
				var y:Variant=b.get(field)
				if x is float:
					max_delta=maxf(max_delta,absf(x-y))
					if x!=y:
						failures+=1
						print(entry.id," ",version," ",field," ",x," ",y)
				elif x!=y:failures+=1
			if Parts.rating(a).score!=Parts.rating(b).score:scores+=1
			builds+=1
	print("PARITY ",JSON.stringify({"models":Catalog.all().size(),"builds":builds,"templates":seen.size(),"slots":pools.size(),"failures":failures,"rating_changes":scores,"max_float_delta":max_delta}))
	check(builds>=768 and seen.size()==Parts.all().size()+Parts.BLACK_MARKET.size() and failures==0 and scores==0,"full roster slot order and host stats match local tuning")
