extends RefCounted
## Pure, deterministic minigame state. No access to the economy or world.
const PROFILES = {
	"generic":{"kg_per_unit":8,"seconds":30.0,"stations":["Collection A","Collection B","Collection C"],"gate":"display","tool":"Interact","items":[["Valuable bundle",7,2,"box"],["Cash bundle",6,1,"cash"],["Collectible",8,3,"diamond"]]},
	"warehouse":{"kg_per_unit":18,"seconds":45.0,"stations":["Cargo A","Cargo B","Cargo C","Cargo D"],"gate":"display","tool":"Interact","items":[["Cargo crate",12,5,"box"],["Small package",6,2,"box"],["Valuable bundle",9,3,"box"],["Collectible",4,1,"diamond"]]},
	"jewelry":{"kg_per_unit":10,"seconds":35.0,"stations":["Diamond display","Watch display","Gold display","Luxury collection"],"gate":"glass","tool":"Hammer","items":[["Diamond ring",8,1,"diamond"],["Gold necklace",6,2,"necklace"],["Luxury watch",9,2,"watch"],["Gemstone",5,1,"diamond"]]},
	"convenience":{"kg_per_unit":4,"seconds":20.0,"stations":["Checkout A","Checkout B","Counter display"],"gate":"drawer","tool":"Interact","items":[["Cash bundle",6,1,"cash"],["Cash roll",3,1,"cash"],["Collectible pack",4,2,"box"]]},
	"pawn":{"kg_per_unit":10,"seconds":35.0,"stations":["Front display","Collectibles","Electronics","Premium display"],"gate":"display","tool":"Interact","items":[["Vintage watch",8,2,"watch"],["Camera",6,3,"box"],["Gold chain",7,1,"necklace"],["Console",9,5,"box"],["Collectible",5,2,"diamond"]]},
	"bank":{"kg_per_unit":25,"seconds":55.0,"stations":["Vault rack A","Vault rack B","Gold display","Reserve rack"],"gate":"open","tool":"Hands","items":[["Cash bundle",6,2,"cash"],["Cash brick",10,4,"cash"],["Gold bar",12,5,"gold"],["Valuable envelope",5,1,"box"]]}
}
var stations: Array[Dictionary]=[]
var bag: Array[Dictionary]=[]
var capacity:=0 # Free vehicle cargo in whole kg, never abstract slots.
var seconds:=0.0
var remaining:=0.0
var max_cash:=0
var max_points:=0
var index:=0
var tier:=""
var tool:=""
var selected_tool:="Hands"
var circuit: Array[int]=[]
var targets: Array[int]=[]
var unlocked:=false
var ended:=false
var rng:=RandomNumberGenerator.new()

static func profile_key(offer: Dictionary) -> String:
	var selected:=str(offer.get("robbery_tier",""))
	if not selected.is_empty():
		return selected if selected!="generic" and PROFILES.has(selected) else ""
	return "generic" if str(offer.get("kind",offer.get("contract_kind","")))=="robbery" else ""

static func supports(offer: Dictionary) -> bool:
	return not profile_key(offer).is_empty()

static func duration(offer: Dictionary, crew_factor: float=1.0) -> float:
	var profile: Dictionary=PROFILES.get(profile_key(offer),{})
	var risk_factor:=float({"quick":0.8,"standard":1.0,"maximum":1.2}.get(str(offer.get("robbery_risk","standard")),1.0))
	return clampf(float(profile.get("seconds",25.0))*risk_factor/clampf(crew_factor,0.65,1.0),8.0,90.0)

## Canonical game cargo capacity is kg, not trunk volume. Reject invalid loads.
static func free_capacity_kg(total_kg:int,occupied_kg:float)->int:
	if total_kg<0 or total_kg>2000 or not is_finite(occupied_kg) or occupied_kg<0.0:return 0
	return maxi(0,floori(float(total_kg)-occupied_kg))

static func minimum_kg(offer:Dictionary)->int:
	var profile:Dictionary=PROFILES.get(profile_key(offer),{})
	if profile.is_empty():return 0
	var weight_factor:float=float({"quick":.65,"standard":1.0,"maximum":1.35}.get(str(offer.get("robbery_risk","standard")),1.0))
	var minimum:=2001
	for item in profile.items:minimum=mini(minimum,ceili(float(item[2])*float(profile.kg_per_unit)*weight_factor))
	return minimum

func begin(offer: Dictionary, maximum_cash: int, seed_value: int, crew_factor: float=1.0,cargo_kg:int=0) -> bool:
	if not supports(offer) or maximum_cash<=0 or cargo_kg<=0 or cargo_kg>2000:return false
	tier=profile_key(offer)
	var profile: Dictionary=PROFILES[tier]
	rng.seed=seed_value
	stations.clear();bag.clear();circuit.clear();targets.clear()
	index=0;ended=false;unlocked=tier!="bank"
	seconds=duration(offer,crew_factor);remaining=seconds;max_cash=maximum_cash
	capacity=cargo_kg;tool=str(profile.tool);selected_tool=tool
	var weight_factor:float=float({"quick":.65,"standard":1.0,"maximum":1.35}.get(str(offer.get("robbery_risk","standard")),1.0))
	for i in profile.stations.size():
		var items: Array[Dictionary]=[]
		for j in range(5 if tier=="convenience" else 6):
			var item: Array=profile.items[rng.randi_range(0,profile.items.size()-1)]
			items.append({"id":"%d:%d"%[i,j],"name":item[0],"points":int(item[1])+rng.randi_range(0,3),"weight_kg":ceili(float(item[2])*float(profile.kg_per_unit)*weight_factor),"art":item[3]})
		var gate: String=profile.gate
		if tier=="pawn" and i%2==1:gate="open"
		var hits: int=2+(int(i)%2) if gate=="glass" else (1 if gate!="open" else 0)
		stations.append({"name":profile.stations[i],"gate":gate,"hits":hits,"initial_hits":hits,"items":items})
	if not unlocked:
		for i in 6:
			var target:=rng.randi_range(0,3)
			targets.append(target);circuit.append((target+rng.randi_range(1,3))%4)
	max_points=0
	var lightest:=2001
	for station in stations:
		for item in station.items:
			max_points+=int(item.points)
			lightest=mini(lightest,int(item.weight_kg))
	return max_points>0 and lightest<=capacity

## Site-wide value is independent of the selected car. A larger vehicle
## can carry more of the same generated value, but never exceed the offer cap.
func points() -> int:
	var total:=0
	for item in bag:total+=int(item.points)
	return total

func used() -> int:
	var total:=0
	for item in bag:total+=int(item.weight_kg)
	return total

func fraction() -> float:
	return clampf(float(points())/float(maxi(1,max_points)),0.0,1.0)

func cash() -> int:
	return floori(float(max_cash)*fraction())

func live() -> bool:
	return not ended and remaining>0.0

func tick(dt: float) -> bool:
	if ended:return false
	remaining=maxf(0.0,remaining-maxf(0.0,dt))
	return remaining<=0.0

func navigate(delta: int) -> bool:
	if not live() or not unlocked:return false
	var next:=clampi(index+delta,0,stations.size()-1)
	if next==index:return false
	index=next;return true

func interact() -> bool:
	if not live() or not unlocked or selected_tool!=tool or int(stations[index].hits)<=0:return false
	stations[index].hits=int(stations[index].hits)-1
	return true

func rotate_tile(tile: int) -> bool:
	if not live() or unlocked or tile<0 or tile>=circuit.size():return false
	circuit[tile]=(circuit[tile]+1)%4
	unlocked=circuit==targets
	return true

func item_available(id: String) -> bool:
	if not live() or not unlocked or int(stations[index].hits)>0:return false
	for item in stations[index].items:
		if str(item.id)==id:return true
	return false

func collect(id: String) -> bool:
	if not item_available(id):return false
	var items: Array=stations[index].items
	for i in items.size():
		var item: Dictionary=items[i]
		if str(item.id)!=id:continue
		if used()+int(item.weight_kg)>capacity:return false
		bag.append(item);items.remove_at(i)
		return true
	return false

func discard(id: String) -> bool:
	if not live():return false
	for i in bag.size():
		if str(bag[i].id)!=id:continue
		var item: Dictionary=bag[i]
		var origin:=int(id.get_slice(":",0))
		stations[origin].items.append(item)
		bag.remove_at(i);return true
	return false

## Shared deterministic command validation for a remote minigame player.
func apply_action(action: String, value: Variant) -> bool:
	if not live():return false
	match action:
		"tool":
			if not value is String or value not in ["Hands",tool]:return false
			selected_tool=value
			return true
		"navigate":
			return value is int and value in [-1,1] and navigate(value)
		"rotate":
			return value is int and rotate_tile(value)
		"interact":
			return interact()
		"collect":
			return value is String and value.length()<=16 and collect(value)
		"discard":
			return value is String and value.length()<=16 and discard(value)
	return false

func finish() -> float:
	if ended:return 0.0
	ended=true
	return fraction()
