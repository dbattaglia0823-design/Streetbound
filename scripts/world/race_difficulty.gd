extends RefCounted
## Runtime race challenge: independent of map-editor metadata and career inventory.
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const CHOICES := ["easy", "medium", "hard"]
const DEFAULT := "medium"
const DRIVER := {"easy":"rookie", "medium":"amateur", "hard":"elite"}
const TIERS := {"easy":["Common","Uncommon"], "medium":["Rare","Epic"], "hard":["Legendary"]}

static func valid(value: String) -> bool:
	return value in CHOICES

## An omitted authored opponent pool is an automatic grid, not a clone
## race. Pick stock performance peers of the player's selected model;
## installed upgrades, ownership and price never alter the stock class.
## Use nearest classes only when the exact class cannot fill the grid.
static func fallback_opponents(selected:Dictionary,config:VehicleConfig,count:int)->Array[String]:
	var ids:Array[String]=[]
	if config==null or count<=0:return ids
	var wanted:Dictionary=SelectionMeta.stock_rating(selected) if not selected.is_empty() else Parts.rating(config)
	var order:=["E","D","C","B","A","S"]
	var target_class:=order.find(str(wanted.get("class","")))
	if target_class<0:return ids
	var player_id:=str(selected.get("id",config.audio_sample_id))
	var target_score:=int(wanted.get("score",0))
	var ranked:Array[Dictionary]=[]
	for entry in Catalog.all():
		var id:=str(entry.get("id",""))
		if id.is_empty() or id==player_id:continue
		var rating:=SelectionMeta.stock_rating(entry)
		var grade:=order.find(str(rating.get("class","")))
		if grade<0:continue
		ranked.append({"id":id,"class_delta":absi(target_class-grade),"score_delta":absi(target_score-int(rating.get("score",0)))})
	ranked.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		if int(a.class_delta)!=int(b.class_delta):return int(a.class_delta)<int(b.class_delta)
		if int(a.score_delta)!=int(b.score_delta):return int(a.score_delta)<int(b.score_delta)
		return str(a.id)<str(b.id))
	# A small, close-performing pool gives repeatable fairness and variety
	# between starts. The race shuffles once and cannot repeat a model until
	# the selected pool has been exhausted.
	var exact:=ranked.filter(func(row:Dictionary)->bool:return int(row.class_delta)==0)
	var limit:=mini(ranked.size(),maxi(count,mini(exact.size(),maxi(12,count*3))))
	for i in limit:ids.append(str(ranked[i].id))
	if ids.is_empty() and not selected.is_empty():ids.append(player_id)
	return ids

## Read the routed course once at staging; not every frame or per rival.
## A single-layer raised/depressed route samples its physical deck, never
## terrain below/above. Verified mixed-grade dedicated circuits are paved.
static func surface_profile(world: Node, route: PackedVector2Array, ground: bool, competition: String="standard", layer: int=0) -> String:
	var weights := {"Dirt":0.0,"Gravel":0.0,"Sand":0.0,"Paved":0.0}
	if is_instance_valid(world) and world.has_method("surface_at") and (ground or layer!=0) and route.size()>=2:
		var length := 0.0
		for i in range(1,route.size()):
			length+=route[i-1].distance_to(route[i])
		# A distance-weighted bounded sample across the actual routed legs.
		var interval:=maxf(6.0,length/200.0)
		var carry:=interval*.5
		for i in range(1,route.size()):
			var a:=route[i-1]
			var b:=route[i]
			var span:=a.distance_to(b)
			if span<=.001:continue
			while carry<=span:
				var at:=a.lerp(b,carry/span)
				var material:="ASPHALT"
				if ground:
					var contact:Dictionary=world.call("surface_at",at*20.0)
					material=str(contact.get("name","ASPHALT")).to_upper()
				elif world is Node2D:
					var grade:=ObjectiveLayer.contact(world,at,layer)
					var data:Dictionary=world.get("data")
					var road_id:=int(grade.get("road",-1))
					if road_id>=0 and road_id<data.get("roads",[]).size():material=str(data.roads[road_id].get("surface","ASPHALT")).to_upper()
				var key:=str({"GRAVEL":"Gravel","DIRT":"Dirt","SAND":"Sand","GRASS":"Dirt","MUD":"Dirt","MUDDY":"Dirt"}.get(material,"Paved"))
				weights[key]+=1.0
				carry+=interval
			carry-=span
	return _classify_surface(weights,competition)

## Mixed-elevation routes must use the actual directed lane spans, never
## the XY surface above a tunnel. Span begin/end are in world pixels;
## their common unit cancels in the distance-weighted classification.
static func surface_profile_from_plans(roads:Array, edges:Array, plans:Array, competition:String="standard") -> String:
	var weights:={"Dirt":0.0,"Gravel":0.0,"Sand":0.0,"Paved":0.0}
	if plans.is_empty():return _classify_surface(weights,competition)
	for plan in plans:
		var spans:Array=plan.get("spans",[])
		if spans.is_empty():return _classify_surface({"Dirt":0.0,"Gravel":0.0,"Sand":0.0,"Paved":0.0},competition)
		for span in spans:
			var edge_id:=int(span.get("edge",-1))
			if edge_id<0 or edge_id>=edges.size():continue
			var road_id:=int(edges[edge_id].get("road",-1))
			if road_id<0 or road_id>=roads.size():continue
			var distance:=maxf(0.0,float(span.get("end",0.0))-float(span.get("begin",0.0)))
			if not is_finite(distance):continue
			var material:=str(roads[road_id].get("surface","ASPHALT")).to_upper()
			var key:=str({"GRAVEL":"Gravel","DIRT":"Dirt","SAND":"Sand","GRASS":"Dirt","MUD":"Dirt","MUDDY":"Dirt"}.get(material,"Paved"))
			weights[key]+=distance
	return _classify_surface(weights,competition)

static func _classify_surface(weights:Dictionary,competition:String)->String:
	var loose:=float(weights.Dirt)+float(weights.Gravel)+float(weights.Sand)
	var total:=loose+float(weights.Paved)
	var loose_kind:="Dirt"
	for kind in ["Gravel","Sand"]:
		if float(weights[kind])>float(weights[loose_kind]):loose_kind=kind
	if loose>0.0 and (competition in ["rally","offroad"] or loose/maxf(total,1.0)>=.32):
		return loose_kind
	if competition in ["rally","offroad"] and total==0.0:return "Dirt"
	if loose>0.0 and loose/maxf(1.0,total)>.12:return "Mixed"
	return "Paved"

## A single honest, context-matched part in every slot, with the same native
## bounded stat rolls and compatibility checks as earned player parts.
static func roll_parts(entry: Dictionary, difficulty: String, surface: String, definition: Dictionary, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	if not valid(difficulty) or rng==null:return result
	var competition:=str(definition.get("competition","standard"))
	var circuit:=str(definition.get("mode","sprint"))=="circuit"
	var category:=str(definition.get("category","street"))
	var drag:=category=="drag" or str(definition.get("race_kind",""))=="drag" or str(definition.get("name","")).to_lower().contains("drag")
	var offroad:=surface in ["Dirt","Gravel","Sand"]
	var preferences: Dictionary={
		"engine":["Torque","Lightweight"] if offroad else (["High RPM","Lightweight"] if circuit else ["Street","Torque"]),
		"turbo":["Spool","Midrange"] if offroad or circuit else (["Peak","Midrange"] if drag else ["Balanced","Spool"]),
		"transmission":["Launch","Street"] if offroad else (["Track"] if circuit else (["Launch","Top Speed"] if drag else ["Street","Top Speed"])),
		"tires":[surface] if offroad else (["All-Round"] if surface=="Mixed" else (["Drift"] if competition=="drift" else (["Drag"] if drag else ["Grip","All-Round"] if not circuit else ["Grip"]))),
		"suspension":[surface] if offroad else (["Balanced"] if surface=="Mixed" else (["Drift"] if competition=="drift" else (["Grip","Precision"] if circuit else ["Balanced","Grip"]))),
		"nitrous":["Endurance","Rapid Refill"] if circuit or offroad else (["Sprint"] if drag else ["Sprint","Balanced"])
	}
	for slot in Parts.SLOTS:
		var candidates: Array[Dictionary]=[]
		var preferred: Array[Dictionary]=[]
		for part in Parts.in_slot(slot):
			if str(part.get("rarity","")) not in TIERS[difficulty] or not Parts.compatible_with_vehicle(part,entry):continue
			if not bool(part.get("race_drop_enabled",true)):continue
			candidates.append(part)
			if str(part.get("specialty","")) in preferences[slot]:preferred.append(part)
		var pool:=preferred if not preferred.is_empty() else candidates
		if pool.is_empty():continue
		# Stable order for deterministic seeded tests independent of JSON ordering.
		pool.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return str(a.id)<str(b.id))
		var template:Dictionary=pool[rng.randi_range(0,pool.size()-1)]
		var item:=Parts.make_item(str(template.id),"rival-"+slot,str(rng.randi())+"|"+str(rng.randi()))
		var rolled:=Parts.resolve_item(item)
		if not rolled.is_empty():result.append(rolled)
	return result

## Solo challenges have an actual timed or score target even without rivals.
## This is a run-only copy: authored reward bands, prices and unlocks stay intact.
static func challenge_settings(definition: Dictionary, difficulty: String, length_m: float) -> Dictionary:
	var d:=difficulty if valid(difficulty) else DEFAULT
	var settings:=definition.duplicate(true)
	var factor:=float({"easy":1.35,"medium":1.0,"hard":.78}[d])
	if str(definition.get("competition",""))=="drift":
		settings["drift_goal"]=clampi(roundi(float(definition.get("drift_goal",500))/factor),100,1000000)
	elif definition.get("enemy_starts",[]).is_empty() and float(settings.get("time_limit",0))<=0.0 and length_m>0.0:
		# No authored time cap: conservative time-trial target based on course
		# length and an attainable 54 km/h average, including launch overhead.
		settings["time_limit"]=clampf((length_m*float(settings.get("laps",1))/15.0+15.0)*factor,20.0,7200.0)
		return settings
	if float(settings.get("time_limit",0))>0.0:
		settings["time_limit"]=clampf(float(settings.time_limit)*factor,1.0,7200.0)
	return settings

static func challenge_text(definition: Dictionary,difficulty:String,length_m:float) -> String:
	if not definition.get("enemy_starts",[]).is_empty():
		return "AI: "+"/".join(TIERS.get(difficulty,TIERS.medium))+" upgrades"
	var settings:=challenge_settings(definition,difficulty,length_m)
	if str(settings.get("competition",""))=="drift":
		return "Target: %s drift points"%str(settings.drift_goal)
	var limit:=ceili(float(settings.get("time_limit",0.0)))
	return "Time target: %d:%02d"%[limit/60,limit%60] if limit>0 else "Complete the course"
