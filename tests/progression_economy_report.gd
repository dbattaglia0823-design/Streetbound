extends SceneTree
## Read-only deterministic QA. Uses actual catalog, authored event rewards,
## and settlement/loot rules in in-memory wallets. Not a gameplay time study.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Event=preload("res://scripts/world/authored_event_rules.gd")
const MP=preload("res://scripts/network/online_race_rewards.gd")
const GRADES=["E","D","C","B","A","S"]
const SAMPLES=4096
const SEED="economy-b-20261223"
var report:Dictionary={}

func _initialize()->void:call_deferred("run")

func source(path: String)->Dictionary:
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	return JSON.parse_string(FileAccess.get_file_as_string(str(descriptor.source)))

func point(raw:Dictionary)->Vector2:
	return Vector2(float(raw.x),float(raw.y))

func route_length(event: Dictionary)->float:
	var route:Array=event.get("points",[])
	var meters:=0.0
	for i in range(1,route.size()):
		meters+=point(route[i-1]).distance_to(point(route[i]))
	if event.get("mode","")=="circuit" and route.size()>2:
		meters+=point(route[-1]).distance_to(point(route[0]))
	return meters*maxi(1,int(event.get("laps",1)))

func estimate_race_sec(event:Dictionary)->float:
	# Transparent, fixed scenario assumption: 72km/h progressing on laid
	# courses, 45s prep/return; not a measured player's actual finish time.
	return maxf(45.0,route_length(event)/20.0)+45.0

func class_summary()->Dictionary:
	var groups:Dictionary={}
	for grade in GRADES:groups[grade]=[]
	for entry in Catalog.all():
		var grade:=str(Parts.rating(Catalog.make_configuration(entry))["class"])
		groups[grade].append({"id":entry.id,"price":int(entry.price_usd),"level":int(entry.get("required_player_level",1)),"reference":int(entry.reference_price_usd)})
	var result:Dictionary={}
	for grade in GRADES:
		var rows:Array=groups[grade]
		rows.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.price<b.price)
		var prices:Array=rows.map(func(row:Dictionary)->int:return row.price)
		var levels:Array=rows.map(func(row:Dictionary)->int:return row.level)
		levels.sort()
		result[grade]={"count":rows.size(),"min":rows[0] if not rows.is_empty() else {},"median_price":prices[prices.size()/2] if not prices.is_empty() else 0,"max_price":prices[-1] if not prices.is_empty() else 0,"median_unlock":levels[levels.size()/2] if not levels.is_empty() else 0}
	var starter:=Catalog.find_by_id(Wallet.STARTER_ID)
	result["starter"]={"id":starter.id,"grade":Parts.rating(Catalog.make_configuration(starter))["class"],"cash":Wallet.STARTING_CASH}
	return result

func drop_stats(info:Dictionary,kind:String,guarantee:bool)->Dictionary:
	var rule:=Loot.settings(info,kind,guarantee)
	var tiers:Array[int]=[0,0,0,0,0]
	var drops:=0
	var rare_finishes:=0
	var misses:=0
	for i in SAMPLES:
		var got:=Loot.draw(rule,SEED+"/"+str(i),misses)
		if got.is_empty():
			misses=mini(Loot.MAX_MISSES,misses+1)
		else:
			misses=0
			drops+=1
		var rare:=false
		for tier in got:
			tiers[tier]+=1
			rare=rare or tier>=2
		rare_finishes+=int(rare)
	return {"rank":rule.rank,"quality":rule.quality,"parts_per_finish":float(tiers[0]+tiers[1]+tiers[2]+tiers[3]+tiers[4])/SAMPLES,"finish_with_parts":float(drops)/SAMPLES,"finish_with_rare_plus":float(rare_finishes)/SAMPLES,"tiers":tiers}

func authored_race_rows(doc:Dictionary)->Array:
	var rows:Array=[]
	for race in doc.get("races",[]):
		var seconds:=estimate_race_sec(race)
		var kind:="circuit" if str(race.get("mode",""))=="circuit" else "street"
		var offline:=int(race.get("reward_cash",0))
		var xp:=int(race.get("reward_car_xp",0))
		var online:=MP.payouts(kind,1,race)
		rows.append({"name":race.name,"repeatable":race.get("repeatable",true),"require_driver":race.get("required_player_level",1),"require_car":race.get("required_car_level",1),"grade":race.get("recommended_grade",""),"meters":roundi(route_length(race)),"scenario_minutes":seconds/60.0,"cash":offline,"car_xp":xp,"driver_xp":race.get("reward_player_xp",0),"first_cash":offline+int(race.get("first_win_reward_cash",0)),"cash_per_success_hour":offline*3600.0/seconds,"online_cash":online.get("cash",0),"online_driver_xp":online.get("player_xp",0),"online_car_xp":online.get("car_xp",0),"drop":drop_stats(race,kind,true)})
	return rows

func robbery_rows(doc:Dictionary)->Array:
	var offers:Array=[]
	var markers:Dictionary={}
	for marker in doc.get("markers",[]):
		markers[str(marker.id)]=marker
		if marker.get("type","")=="contract_contact":
			for offer in marker.get("properties",{}).get("offers",[]):
				if offer.has("robbery_tier"):offers.append({"offer":offer,"contact":marker})
	var rows:Array=[]
	for item in offers:
		var offer:Dictionary=item.offer
		var cash:=Rules.configured_reward("robbery",offer)
		var robbery:Dictionary=markers.get(str(offer.get("robbery_marker_id","")),{})
		var dest:Dictionary=markers.get(str(offer.get("destination_marker_id","")),{})
		var distance:=point(item.contact).distance_to(point(robbery))+point(robbery).distance_to(point(dest))
		var scenario_sec:=maxf(120.0,distance/16.0+Rules.configured_robbery_hold(offer)+90.0)
		# One location cooldown, assuming success, no rotation delay and no travel
		# detour. Report both activity throughput and cooldown-limited ceiling.
		var cooldown:=Rules.location_cooldown(offer)
		var effective:=maxf(scenario_sec,float(cooldown))
		var solo:=float(cash.cash)
		var risk:=Rules.configured_wanted("robbery",offer)
		rows.append({"tier":offer.robbery_tier,"heat":risk,"required_rep":Rules.required_rep(offer),"alternatives":offer.get("robbery_marker_ids",[]).size(),"cash":cash.cash,"car_xp":cash.car_xp,"driver_xp":cash.player_xp,"rep":cash.underground_rep,"scenario_minutes":scenario_sec/60.0,"cooldown_min":cooldown/60.0,"cash_per_success_hour":solo*3600.0/scenario_sec,"one_location_ceiling_hour":solo*3600.0/effective,"illustrative_50pct_success_80pct_loot_hour":solo*3600.0/effective*.50*.80,"two_player_each_full":floori(solo/2.0),"four_player_each_80pct":floori(floori(solo/4.0)*.8),"quick_cash":Rules.configured_reward("robbery",Rules.with_robbery_risk(offer,"quick")).cash,"max_cash":Rules.configured_reward("robbery",Rules.with_robbery_risk(offer,"maximum")).cash,"drop":drop_stats(offer,"robbery",false)})
	return rows

func simulate(doc:Dictionary,map_id:String,mode:String)->Dictionary:
	var wallet:=Wallet.new(false)
	var rng:=RandomNumberGenerator.new()
	rng.seed=742619
	var minutes:=0.0
	var summaries:Array=[]
	var milestones:Array=[]
	var available_at:Dictionary={}
	var buying:=mode=="mixed-buy"
	var cars:Array=Catalog.all().map(func(entry:Dictionary)->Dictionary:
		return {"id":entry.id,"price":entry.price_usd,"level":entry.get("required_player_level",1),"grade":str(Parts.rating(Catalog.make_configuration(entry))["class"])})
	cars.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return int(a.price)<int(b.price))
	var events:Array=doc.get("races",[])
	var rows:Array=[]
	for marker in doc.get("markers",[]):
		if marker.get("type","")=="contract_contact":
			for offer in marker.get("properties",{}).get("offers",[]):
				rows.append({"offer":offer,"contact":marker})
	for step in range(1,361 if buying else 121):
		var race_choices:Array=[]
		for race in events:
			if Event.lock_reason(race,wallet,map_id).is_empty():race_choices.append(race)
		var job_choices:Array=[]
		for row in rows:
			var offer:Dictionary=row.offer
			var now:=roundi(minutes*60.0)
			var key:=map_id+"::"+str(row.contact.id)+"_"+str(offer.id)
			if int(available_at.get(key,0))>now or not Rules.rotation_state(offer,now).available:continue
			if Rules.required_rep(offer)<=wallet.underground_reputation and int(offer.get("required_player_level",1))<=wallet.player_level():
				if offer.get("repeatable",true) or not wallet.completed_driving_contracts.has(key):job_choices.append(row)
		var token:="%s/%s/%04d"%[SEED,map_id,step]
		var receipt:Dictionary={}
		# Fixed, seeded 70/30 mixed policy, no exploiting cooldowns. Tiered
		# robberies are represented as their chosen target, not all alternatives.
		var use_job:=not job_choices.is_empty() and (race_choices.is_empty() or (mode.begins_with("mixed") and rng.randf()<.30))
		if use_job:
			var row:Dictionary=job_choices[rng.randi_range(0,job_choices.size()-1)]
			var offer:Dictionary=row.offer
			if offer.has("robbery_marker_ids"):offer=Rules.with_robbery_target(offer,str(offer.robbery_marker_id))
			var key:=map_id+"::"+str(row.contact.id)+"_"+str(offer.id)
			receipt=wallet.record_driving_contract(token,key,str(offer.kind),offer)
			minutes+=maxf(2.0,Rules.configured_time(str(offer.kind),offer)/120.0)
			if Rules.location_cooldown(offer)>0:available_at[key]=roundi(minutes*60.0)+Rules.location_cooldown(offer)
		elif not race_choices.is_empty():
			var race:Dictionary=race_choices[rng.randi_range(0,race_choices.size()-1)]
			var seconds:=estimate_race_sec(race)
			receipt=wallet.record_authored_race(token,seconds,race,Event.event_key(map_id,str(race.id)),true,int(race.get("drift_goal",500))+100)
			minutes+=seconds/60.0
		else:
			print("SCENARIO NO EVENT ",mode," ",step);break
		if receipt.get("result","")!="completed":
			print("SCENARIO STOP ",mode," ",step," ",receipt)
			break
		var stock_grade:=str(Parts.rating(Catalog.make_configuration(Catalog.find_by_id(wallet.active_id)))["class"])
		var best_available:=GRADES.find(stock_grade)
		for entry in cars:
			if int(entry.price)>wallet.balance or int(entry.level)>wallet.player_level() or wallet.owns(str(entry.id)):continue
			best_available=maxi(best_available,GRADES.find(str(entry.grade)))
			if buying and GRADES.find(str(entry.grade))==GRADES.find(stock_grade)+1:
				if wallet.purchase(str(entry.id))=="purchased" and wallet.equip(str(entry.id)):
					milestones.append({"after_events":step,"minutes_assumed":minutes,"grade":entry.grade,"id":entry.id,"price":entry.price,"driver_level":wallet.player_level(),"remaining_cash":wallet.balance})
					stock_grade=str(entry.grade)
				break
		if step in [12,36,72,120,240,360]:
			summaries.append({"completed":step,"current_grade":stock_grade,"best_affordable_grade":GRADES[clampi(best_available,0,5)],"minutes_assumed":minutes,"cash":wallet.balance,"driver_xp":wallet.player_xp,"driver_level":wallet.player_level(),"car_xp":int(wallet.car_xp.get(wallet.active_id,0)),"car_level":wallet.active_car_level(),"rep":wallet.underground_reputation,"inventory":wallet.upgrade_inventory.size(),"highest_install":Progress.highest_upgrade_rarity(wallet.active_car_level())})
	return {"policy":mode,"stages":summaries,"purchases":milestones}

func run()->void:
	var testing:=source("res://worlds/testing-map.json")
	var haven:=source("res://worlds/haven-reach.json")
	report={"classes":class_summary(),"rarity_xp":{},"price_samples":{},"testing_races":authored_race_rows(testing),"haven_races":authored_race_rows(haven),"haven_robbery":robbery_rows(haven),"scenarios":[simulate(testing,"testing-qa","race"),simulate(haven,"haven-qa","race"),simulate(haven,"haven-mixed-qa","mixed"),simulate(haven,"haven-buy-qa","mixed-buy")]}
	for rarity in Progress.RARITY_THRESHOLDS:
		report.rarity_xp[rarity]=Progress.car_threshold(int(Progress.RARITY_THRESHOLDS[rarity]))
	for price in [10000,25000,50000,100000,150000,250000,500000,555555,555556,1000000,2000000,4000000]:
		report.price_samples[str(price)]=Catalog.game_price_usd(price)
	print("PROGRESSION ECONOMY REPORT ",JSON.stringify(report))
	quit()
