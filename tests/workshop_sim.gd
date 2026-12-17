extends SceneTree
## Repeatable production reward and build checks. Durations are policy inputs.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const SEED:=571906
const PROFILES:={
	"Street":"street balanced street grip grip balanced",
	"Circuit":"high-rpm quick-spool track grip precision endurance",
	"Drag":"torque peak-boost launch drag grip sprint",
	"Drift":"torque midrange track drift drift rapid-refill",
	"Dirt":"lightweight quick-spool launch dirt dirt balanced",
	"Rally":"torque quick-spool track gravel gravel endurance",
	"Highway":"high-rpm peak-boost top-speed grip precision endurance",
	"Escape":"lightweight midrange street allround balanced rapid-refill",
	"Daily":"street balanced street allround balanced balanced"}
var flags:Array[String]=[]
var failures:Array[String]=[]
var report:Dictionary={"seed":SEED,"drops":20000,"policies":20,"rarity":{},"stats":{},"builds":[],"classes":{},"careers":[]}

func loot() -> void:
	for i in int(report.drops):
		var token:="bench/%d/%d"%[SEED,i]
		var template:=Parts.reward_template(token,50)
		var part:=Parts.resolve_item(Parts.make_item(template.id,"up-%d"%(i+1),token))
		var tier:=str(part.rarity)
		report.rarity[tier]=int(report.rarity.get(tier,0))+1
		for key in part.modifiers:
			var base:=float(template.modifiers[key])
			if is_zero_approx(base):continue
			var ratio:=float(part.modifiers[key])/base
			if ratio<.799 or ratio>1.201:failures.append("invalid roll "+str(key))
			var dist:Dictionary=report.stats.get(key,{"count":0,"min":2.0,"max":0.0,"sum":0.0})
			dist.count+=1
			dist.min=minf(dist.min,ratio)
			dist.max=maxf(dist.max,ratio)
			dist.sum+=ratio
			report.stats[key]=dist
	for stat in report.stats.values():
		stat.mean=stat.sum/stat.count
		stat.erase("sum")
	if int(report.rarity.get("Legendary",0))<60:flags.append("Fewer than 0.3% Legendary drops at max level")

func builds() -> void:
	var stock:=Catalog.find_by_id(Wallet.STARTER_ID)
	for entry in Catalog.all():
		var letter:=str(Parts.rating(Catalog.make_configuration(entry))["class"])
		report.classes[letter]=int(report.classes.get(letter,0))+1
	var wins:Dictionary={}
	for name in ["Stock"]+PROFILES.keys():
		var config:=Catalog.make_configuration(stock)
		var parts:Array[Dictionary]=[]
		if name!="Stock":
			var keys:=str(PROFILES[name]).split(" ")
			for slot in Parts.SLOTS:
				var id:="%s-%s-rare"%[slot,keys[Parts.SLOTS.find(slot)]]
				var part:=Parts.get_part(id)
				if part.is_empty():failures.append(id)
				else:parts.append(part)
		Parts.apply_to_config(config,parts)
		var record:=Parts.rating(config)
		record.merge({"name":name,"kg":config.mass_kg,"grip":config.tire_grip*config.paved_contact,
			"gravel":config.tire_grip*config.gravel_contact,"dirt":config.tire_grip*config.dirt_contact,
			"drift":config.drift_control,"gear":config.final_drive,"shift":config.auto_shift_duration,"nitrous":config.nitrous_capacity_seconds})
		report.builds.append(record)
	for metric in ["kw_t","grip","launch","braking","gravel","dirt","drift","nitrous"]:
		var best:Dictionary=report.builds[0]
		for row in report.builds:
			if row[metric]>best[metric]:best=row
		wins[best.name]=int(wins.get(best.name,0))+1
	for name in wins:
		if wins[name]>=6:flags.append("Potentially dominant setup "+name)
	report.metric_leads=wins

func simulate(index:int) -> void:
	var rng:=RandomNumberGenerator.new()
	rng.seed=SEED+index
	var w:=Wallet.new(false)
	var elapsed:=0
	var earned:=0
	var spent:=0
	var garage_at:=-1
	var garage:={"id":"marker-bench","type":"garage","properties":{"garage_requires_purchase":true,"garage_price":40000,"garage_required_level":6}}
	var result:Dictionary={"stages":[],"races":0,"contracts":0,"race_cash":0,"job_cash":0,"sale_cash":0,"first_install_s":-1,"max_driver_s":-1}
	var plan:String=["Race","Mixed","Contracts","Mixed + resale"][index%4]
	result.policy=plan
	var best_car:Dictionary={}
	for entry in Catalog.all():
		if str(entry.id)==w.active_id or int(entry.required_player_level)<3:continue
		if best_car.is_empty() or int(entry.price_usd)<int(best_car.price_usd):best_car=entry
	var seen:Dictionary={}
	for i in 360:
		var token:="workshop-%d-%d-%d"%[SEED,index,i]
		var receipt:Dictionary
		var race:=rng.randf()<float([1.0,.55,0.0,.55][index%4])
		if race:
			var finish:=rng.randf_range(12,25)
			elapsed+=roundi(finish)+45
			receipt=w.record_completed_race(token,finish)
			result.races+=1
			result.race_cash+=int(receipt.get("cash",0))
		else:
			var kind:=str(["courier","smuggling","getaway","robbery"][rng.randi_range(0,mini(3,w.player_level()/5))])
			elapsed+=int({"courier":100,"smuggling":140,"getaway":165,"robbery":240}[kind])
			receipt=w.record_driving_contract(token,"fixture::"+kind,kind)
			result.contracts+=1
			result.job_cash+=int(receipt.get("cash",0))
		if receipt.result!="completed":
			failures.append("Settlement "+str(receipt.result))
			return
		earned+=int(receipt.cash)
		if i==0:
			var replay:=w.record_completed_race(token,15.0) if race else w.record_driving_contract(token,"fixture::courier","courier")
			if replay.result=="completed":failures.append("duplicate paid")
		var part:Dictionary=receipt.get("part",{})
		if not part.is_empty():
			if plan=="Mixed + resale" and seen.has(part.id):
				var price:=w.duplicate_sale_price(part.item_uid)
				if price>0 and w.sell_duplicate_part(part.item_uid)=="sold":
					result.sale_cash+=price
					earned+=price
			seen[part.id]=true
		if result.first_install_s<0 and w.active_car_level()>=10:
			for item in w.upgrade_inventory:
				if w.install_part(w.active_id,item.uid)=="installed":
					result.first_install_s=elapsed
					break
		var prior:=w.balance
		if garage_at<0 and w.purchase_garage("fixture",garage)=="purchased":garage_at=elapsed
		if garage_at>0:
			if w.bay_level("fixture",garage)<3:w.improve_bay("fixture",garage)
			elif not best_car.is_empty() and not w.owns(best_car.id):w.purchase(best_car.id)
		spent+=prior-w.balance
		if w.player_level()==100 and result.max_driver_s<0:result.max_driver_s=elapsed
		if i+1 in [30,140,360]:
			result.stages.append({"events":i+1,"seconds":elapsed,"driver":w.player_level(),"car":w.active_car_level(),"income":earned,"spent":spent,"balance":w.balance,"parts":w.upgrade_inventory.size(),"cars":w.owned_count(),"bay":w.bay_level("fixture",garage)})
	if garage_at<0:flags.append(plan+" could not purchase benchmark garage")
	if w.balance>Wallet.STARTING_CASH+spent*2:flags.append(plan+" accumulated over twice its spending in surplus")
	if w.balance!=Wallet.STARTING_CASH+earned-spent:failures.append("ledger")
	result.garage_s=garage_at
	report.careers.append(result)

func _initialize() -> void:
	loot()
	builds()
	for i in int(report.policies):simulate(i)
	report.flags=flags
	report.failures=failures
	var json:=JSON.stringify(report)
	var out:=FileAccess.open("user://workshop_balance.json",FileAccess.WRITE)
	if out==null:quit(1);return
	out.store_string(json)
	out.close()
	print("WORKSHOP REPORT ",json)
	print("WORKSHOP BALANCE: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
