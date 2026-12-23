extends RefCounted
## Event metadata comes from the validated definition. Driver level, owned
## vehicle level and time spent waiting cannot promote an event.
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const NAMES:=["Beginner","Intermediate","Advanced","Expert","Endgame"]
const CHANCE:=[60,80,100,100,100]
const LOW:=[0,0,1,1,2]
const HIGH:=[1,2,2,3,4]
const WEIGHTS:=[[650,250,80,18,2],[450,350,150,45,5],[280,340,260,100,20],[180,220,380,170,50],[100,200,330,270,100]]
const EXTRA_CHANCE:=[.0,.34,.55,.72,.66]
const ROBBERY_TIER_ORDER:=["convenience","pawn","jewelry","warehouse","bank"]
const MAX_MISSES:=3
const GRADES:=["E","D","C","B","A","S"]
const LIMITS:={"loot_min":[0,4],"loot_max":[0,4],"loot_quality":[-1,1]}
const MODES:=["none","stock","current"]
const FOCUS:=["auto","balanced","drag","drift","rally","escape","engine","turbo","transmission","tires","suspension","nitrous"]
const SPECIAL:={"drag":["engine","transmission"],"drift":["tires","suspension"],"rally":["tires","suspension"],"escape":["engine","turbo","nitrous"]}

static func focus(e:Dictionary,kind:String="")->String:
	var value:=str(e.get("loot_focus","auto"))
	if value!="auto":return value
	if kind in ["getaway","smuggling","robbery"]:return "escape"
	if kind=="drag":return "drag"
	return "rally" if e.get("competition")=="offroad" else str(e.get("competition","balanced"))

static func favored(value:String)->Array:
	return SPECIAL.get(value,[value] if value in Parts.SLOTS else [])

static func focus_text(value:String)->String:
	var slots:=favored(value)
	return "Balanced" if slots.is_empty() else "Favors "+", ".join(slots)

static var pools:Dictionary={}

static func valid(event:Dictionary)->bool:
	if not preload("res://scripts/vehicle/overdrive_series.gd").valid_stage(event):return false
	if not event.get("rotation_enabled",true) is bool:return false
	if event.get("loot_focus","auto") not in FOCUS:return false
	for key in LIMITS:
		if not event.has(key):continue
		var n:Variant=event[key]
		if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(n)) or int(n)!=n or n<LIMITS[key][0] or n>LIMITS[key][1]:return false
	if event.has("loot_min")!=event.has("loot_max") or int(event.get("loot_min",0))>int(event.get("loot_max",4)):return false
	if event.get("class_rule","none") not in MODES:return false
	if event.has("recommended_grade") and event.recommended_grade not in GRADES:return false
	return event.get("class_rule","none")=="none" or event.has("recommended_grade")

static func band(e:Dictionary,kind:String="")->int:
	var rank:=maxi(0,["rookie","amateur","pro","elite"].find(str(e.get("difficulty","rookie"))))
	var requirement:=int(e.get("required_player_level",1))
	var level:=4 if requirement>=60 else 3 if requirement>=35 else 2 if requirement>=18 else 1 if requirement>=6 else 0
	var heat:=int(e.get("race_heat",e.get("wanted_level",0)))
	# Campaign profiles have game-owned risk and unlock requirements. Their
	# marker IDs are alternative destinations, never extra objectives.
	if kind=="robbery":
		var campaign:=ROBBERY_TIER_ORDER.find(str(e.get("robbery_tier","")))
		if campaign>=0:return campaign
	var risk:=maxi(0,heat-1)
	if not e.has("difficulty"):rank=maxi(rank,int({"smuggling":1,"getaway":2,"robbery":2}.get(kind,0)))
	if rank==3 and heat>=4:return 4
	return clampi(maxi(maxi(level,rank),risk),0,4)

static func settings(e:Dictionary,kind:String="",guarantee:bool=false,place:int=1,custom_chance:int=-1)->Dictionary:
	var rank:=band(e,kind)
	var lo:=int(e.get("loot_min",LOW[rank]))
	var hi:=int(e.get("loot_max",HIGH[rank]))
	var chance:=int(CHANCE[rank])
	if guarantee and hi>0:lo=maxi(1,lo)
	if custom_chance>=0:
		chance=custom_chance
		if chance==0:hi=0
		if chance<100:lo=0
	elif place>1 and rank<2 and lo==0:chance=maxi(chance,90-10*place)
	if lo>0:chance=100
	if hi==0:chance=0
	return {"focus":focus(e,kind),"rank":rank,"quality":clampi(rank+int(e.get("loot_quality",0)),0,4),"lo":lo,"hi":hi,"chance":chance,"place":place}

static func preview(e:Dictionary,kind:String="",guarantee:bool=false,custom_chance:int=-1)->String:
	var rule:=settings(e,kind,guarantee,1,custom_chance)
	if rule.hi==0:return "Parts off"
	var rates:Array=WEIGHTS[rule.quality]
	var grade:=str(e.get("recommended_grade",""))
	var hint:="" if grade.is_empty() else " · "+str({"stock":"Stock ","current":"Tuned "}.get(e.get("class_rule","none"),"Suggested "))+grade
	return "%s · %d%% · %d–%d parts · %.1f%% Rare+%s"%[NAMES[rule.rank],rule.chance,rule.lo,rule.hi,(rates[2]+rates[3]+rates[4])*.1,hint]+" · "+focus_text(rule.focus)

static func draw(rule:Dictionary,token:String,misses:int,bonus:float=0.0)->Array[int]:
	var tiers:Array[int]=[]
	if rule.chance==0:return tiers
	if misses<MAX_MISSES and posmod((token+"|parts").sha256_text().left(12).hex_to_int(),100)>=int(rule.chance):return tiers
	var rng:=RandomNumberGenerator.new()
	rng.seed=(token+"|activity-v1").sha256_text().left(15).hex_to_int()
	var amount:=maxi(1,rule.lo)
	var extra:=clampf(float(EXTRA_CHANCE[rule.rank])+bonus-.08*(int(rule.place)-1),.12,.83)
	while amount<int(rule.hi) and rng.randf()<extra:amount+=1
	for i in amount:
		var roll:=rng.randi_range(1,1000)
		for tier in 5:
			roll-=int(WEIGHTS[rule.quality][tier])
			if roll<=0:
				tiers.append(tier)
				break
	return tiers

static func item(tier:int,rank:int,token:String,uid:String,family:String,preference:String="balanced")->Dictionary:
	var key:=family+"/"+str(tier)
	if not pools.has(key):
		var pool:Array[String]=[]
		for part in Parts.all().values():
			if part.rarity==Parts.RARITIES[tier] and part.get("race_drop_enabled",true) and (family.is_empty() or family in part.reward_sources):pool.append(str(part.id))
		pool.sort()
		pools[key]=pool
	var ids:Array=pools[key]
	if ids.is_empty():return {}
	var slots:=favored(preference)
	# A separate deterministic coin leaves quantity, rarity and pity untouched.
	if not slots.is_empty() and (token+"|focus").sha256_text().left(8).hex_to_int()%2==0:
		var subset:=key+"/"+preference
		if not pools.has(subset):
			var selected:Array=[]
			# Focus may narrow the already validated source-family pool, but
			# never introduce reward templates from another activity.
			for candidate in ids:
				var template:=Parts.get_part(str(candidate))
				if template.is_empty() or template.slot not in slots:continue
				if preference=="rally" and template.specialty not in ["Dirt","Gravel","Sand"]:continue
				if preference=="drift" and template.specialty!="Drift":continue
				selected.append(template.id)
			selected.sort()
			pools[subset]=selected
		if not pools[subset].is_empty():ids=pools[subset]
	var id:=str(ids[posmod((token+"|model").sha256_text().left(12).hex_to_int(),ids.size())])
	var result:=Parts.make_item(id,uid,token)
	# Best of two on a subset of demanding events. Store only the winning
	# ordinary seed, so old rolls and the online reconstruction stay identical.
	if posmod((token+"|bonus").hash(),100)<rank*12:
		var alternate:=Parts.make_item(id,uid,token+"|second")
		if potency(alternate)>potency(result):result=alternate
	return result

static func potency(raw:Dictionary)->float:
	var mods:Dictionary=Parts.resolve_item(raw).modifiers
	var original:Dictionary=Parts.get_part(raw.template).modifiers
	var score:=0.0
	for key in mods:
		if is_zero_approx(original[key]):continue
		var direction:=-1 if key in ["mass_kg","auto_shift_duration","shift_duration","nitrous_recharge_seconds","boost_spool_seconds"] else 1
		score+=direction*(float(mods[key])-float(original[key]))/absf(original[key])
	return score/maxi(1,mods.size())
