extends SceneTree
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Seed:=8675309
const COUNT:=20000
var report:={"seed":Seed,"trials":[],"careers":[],"flags":[]}
var errors:Array=[]
func check(ok:bool,tag:String)->void:
	if not ok and tag not in errors:errors.append(tag)

func sample(band:int)->void:
	var info:={"difficulty":["rookie","amateur","pro","elite","elite"][band],"required_player_level":[1,6,18,35,60][band]}
	var rule:=Loot.settings(info,"courier")
	check(rule.rank==band,"level mapping")
	var row:={"label":Loot.NAMES[band],"n":COUNT,"counts":[0,0,0,0,0],"rarities":[0,0,0,0,0],"parts":0,"miss_max":0,"base_hits":0,"mean_quality":0.0,"roll_bins":[0,0,0,0,0],"minutes":[1.7,2.1,2.5,3.1,3.8][band]}
	var misses:=0
	var old:=[0,0,0,0,0]
	for i in COUNT:
		var token:="redline/%d/%d/%d"%[Seed,band,i]
		var result:=Loot.draw(rule,token,misses)
		var base:=result if misses<3 else Loot.draw(rule,token,0)
		if not base.is_empty():row.base_hits+=1
		misses=misses+1 if result.is_empty() else 0
		row.miss_max=maxi(row.miss_max,misses)
		row.counts[result.size()]+=1
		row.parts+=result.size()
		for j in result.size():
			var tier:=result[j]
			row.rarities[tier]+=1
			var raw:=Loot.item(tier,band,token+"/"+str(j),"up-%d"%(i*4+1+j),"")
			var quality:=Loot.potency(raw)
			row.mean_quality+=quality
			row.roll_bins[clampi(floori((quality+.20)/.08),0,4)]+=1
			check(is_finite(quality) and absf(quality)<.202,"roll outside generator bounds")
		var legacy:=Parts.reward_template(token,50)
		old[Parts.RARITIES.find(legacy.rarity)]+=1
	row.legacy_rarities=old
	row.mean_quality/=row.parts
	row.parts_hour=row.parts*60.0/(row.minutes*COUNT)
	check(row.miss_max==0 and row.counts[1]==COUNT and row.parts==COUNT,"one guaranteed part per eligible result")
	check(absf(row.base_hits/float(COUNT)-rule.chance*.01)<.016,"hit rate")
	for i in 5:
		var p:=float(Loot.WEIGHTS[band][i])*.001
		check(absf(row.rarities[i]-row.parts*p)<=maxf(5,5*sqrt(row.parts*p*(1-p))),"rarity tolerance "+str(band)+"/"+str(i))
	# Longer higher-tier events retain improved rarity, not inflated quantity.
	report.trials.append(row)

func career(index:int,plan:String)->void:
	var rng:=RandomNumberGenerator.new()
	rng.seed=Seed+index
	var w:=Wallet.new(false)
	var garage:={"type":"garage","id":"marker-home","properties":{"garage_requires_purchase":true,"garage_price":40000,"garage_required_level":6}}
	var state:={"plan":plan,"index":index,"attempts":360,"success":0,"minutes":0.0,"earned":0,"old_sale":0,"resale":0,"parts":0,"first_s":-1,"garage_s":-1,"second_s":-1,"upgrades":[],"best_s":-1}
	if plan=="endgame":w.player_xp=Progress.player_threshold(60)
	if plan=="championship":w.select_series("Street Cup")
	state.class_seconds={}
	var cars:=Catalog.all().duplicate()
	cars.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.price_usd<b.price_usd)
	var scores:Dictionary={}
	var clock:=0
	for i in 360:
		var token:="progress-%d-%d-%d"%[Seed,index,i]
		var race:=rng.randf()<float({"race":1.0,"courier":0.0,"drift":1.0,"championship":1.0,"online":1.0}.get(plan,.55))
		var finish:=rng.randf_range(12,25)
		var hit:bool=rng.randf()<[1.0,.85,.65][index%3]
		var tier:=0 if plan in ["race","courier"] else mini(4,w.player_level()/18)
		var settings:={"difficulty":["rookie","amateur","pro","elite","elite"][tier],"required_player_level":[1,6,18,35,60][tier]}
		var kind:=str(["courier","smuggling","getaway","robbery","robbery"][tier])
		clock+=roundi(45+finish) if race else int([100,140,165,210,240][tier])
		if not hit:continue
		var receipt:Dictionary
		if plan=="online":
			receipt=w.record_multiplayer_race("a".repeat(48),i+1,rng.randi_range(1,4),roundi(finish*1000),"circuit",w.active_id,settings)
		elif plan=="drift":
			settings.merge({"mode":"sprint","competition":"drift","loot_focus":"drift","reward_cash":800+250*tier,"reward_player_xp":600,"reward_car_xp":400})
			receipt=w.record_authored_race(token,finish,settings,"qa::drift",false,2000)
		elif race:
			receipt=w.record_completed_race(token,finish) if tier==0 else w.record_authored_race(token,finish,settings.merged({"mode":"sprint","reward_cash":600+250*tier,"reward_car_xp":450,"reward_player_xp":620}),"qa::stage"+str(tier))
		else:receipt=w.record_driving_contract(token,"qa::job-"+kind,kind,settings)
		check(receipt.result=="completed","career settlement")
		if receipt.result!="completed":continue
		state.success+=1
		state.earned+=receipt.cash
		for part in receipt.parts:
			state.parts+=1
			if plan in ["sell","collect"]:
				var price:=w.duplicate_sale_price(part.item_uid)
				if price>0 and w.sell_duplicate_part(part.item_uid)=="sold":
					state.resale+=price
					state.old_sale+=Parts.SALE_VALUES[Parts.RARITIES.find(part.rarity)]
		# Use the actual installed configuration. Test new candidates and revisit
		# locked copies on a level change. Keep an improvement of at least one point.
		var key:=w.active_id
		var level:=w.active_car_level()
		var unlocked:bool=not scores.has(key) or level!=scores[key][0]
		var cfg:=Catalog.make_configuration(Catalog.find_by_id(key))
		w.apply_car_upgrades(cfg,key)
		var score:=int(Parts.rating(cfg).score)
		var start_score:=score
		var candidates:Array=w.upgrade_inventory if unlocked else receipt.parts
		for raw in candidates:
			var uid:=str(raw.get("uid",raw.get("item_uid","")))
			if uid.is_empty():continue
			var found:=w.get_upgrade_item(uid)
			if found.is_empty():continue
			var first:=Parts.resolve_item(found)
			if not Progress.can_install_rarity(level,first.rarity):continue
			if state.first_s<0:state.first_s=clock
			if plan not in ["optimize","fleet","drift"]:break
			var row:Array[Dictionary]=[first]
			for other in w.installed_templates(key):
				if other.slot!=first.slot:row.append(other)
			var candidate:=Catalog.make_configuration(Catalog.find_by_id(key))
			Parts.apply_to_config(candidate,row)
			var rank:=int(Parts.rating(candidate).score)
			if rank>score and w.install_part(key,uid)=="installed":score=rank
		scores[key]=[level,score]
		if score>start_score:
			state.upgrades.append(clock)
			state.best_s=clock
		var grade:=w.grade_for("current")
		if not state.class_seconds.has(grade):state.class_seconds[grade]=clock
		if state.garage_s<0 and w.purchase_garage("test",garage)=="purchased":state.garage_s=clock
		if state.garage_s>0 and w.bay_level("test",garage)<3:w.improve_bay("test",garage)
		if w.bay_level("test",garage)==3 and (plan in ["collect","fleet"] or (plan!="optimize" and w.owned_count()<2)):
			for car in cars:
				if w.owns(car.id) or not w.can_buy_at_level(car):continue
				if int(car.price_usd)+10000>w.balance:break
				if w.purchase(car.id)=="purchased":
					if state.second_s<0:state.second_s=clock
					if plan in ["collect","fleet"] and i%2==0:w.equip(car.id)
					break
	state.pending=w.inbox.count
	state.titles=w.tour.titles
	state.minutes=clock/60.0
	state.balance=w.balance
	state.level=w.player_level()
	state.cars=w.owned_count()
	state.inventory=w.upgrade_inventory.size()
	state.spent=Wallet.STARTING_CASH+state.earned+state.resale-state.balance
	if state.resale>state.earned:report.flags.append(plan+" resale > earned")
	report.careers.append(state)

func _initialize()->void:
	for band in 5:sample(band)
	for i in 6:
		for plan in ["race","courier","optimize","sell","collect","fleet","drift","online","championship","endgame","mixed"]:career(i,plan)
	report.errors=errors
	print("REDLINE BALANCE ",JSON.stringify(report))
	print("REDLINE MODEL: ","PASS" if errors.is_empty() else str(errors))
	quit(0 if errors.is_empty() else 1)
