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
const SYMBOLS=["Circle","Triangle","Square","Diamond","Star","Hexagon"]
const MAX_CHALLENGE_ACTIONS:=512
const WRONG_PENALTY_SECONDS:=0.35
const MAX_CHALLENGE_PENALTY_SECONDS:=3.0
var challenges:Array[Dictionary]=[]
var bank_challenge:Dictionary={}
var challenge_actions:=0
var challenge_penalty:=0.0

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
	challenges.clear();bank_challenge.clear();challenge_actions=0;challenge_penalty=0.0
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
	# Isolate challenge randomness from the stable item generator. Every
	# item, point roll, kg, site maximum and offer duration above stays exact.
	var challenge_rng:=RandomNumberGenerator.new()
	challenge_rng.seed=seed_value ^ 0x5A17C0DE
	if tier=="bank":bank_challenge=_new_challenge(challenge_rng)
	else:
		for i in stations.size():
			challenges.append(_new_challenge(challenge_rng))
			stations[i].hits=maxi(1,int(stations[i].hits))
			stations[i].initial_hits=stations[i].hits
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

# Old wire commands intentionally fail closed. No compatibility shortcut
# may open a station without completing its actual puzzle.
func interact() -> bool:return false
func rotate_tile(_tile:int) -> bool:return false

func _shuffle(values:Array,r:RandomNumberGenerator)->void:
	for i in range(values.size()-1,0,-1):
		var j:=r.randi_range(0,i)
		var swap:Variant=values[i];values[i]=values[j];values[j]=swap

func _symbols_sequence(r:RandomNumberGenerator,count:int)->Array:
	var sequence:Array=[]
	for i in count:
		var next:=r.randi_range(0,3)
		if i>0 and next==int(sequence[-1]):next=(next+r.randi_range(1,3))%4
		sequence.append(next)
	return sequence

func _new_challenge(r:RandomNumberGenerator)->Dictionary:
	var state:Dictionary={"phase":"play","done":false,"progress":0,"target":0,"hint":"","selected":[],"symbols":[],"sequence":[],"value":0,"goal":0}
	match tier:
		"generic":
			var symbol:=r.randi_range(0,5)
			state.symbols=[symbol,symbol]
			for i in 4:state.symbols.append((symbol+r.randi_range(1,5))%6)
			_shuffle(state.symbols,r)
			state.sequence=[symbol];state.target=2
		"convenience":
			state.symbols=[0,1,2,3];_shuffle(state.symbols,r)
			state.sequence=_symbols_sequence(r,3);state.target=state.sequence.size()
		"warehouse":
			for i in 5:state.symbols.append(r.randi_range(1,6))
			var choices:Array=[0,1,2,3,4];_shuffle(choices,r)
			state.goal=int(state.symbols[choices[0]])+int(state.symbols[choices[1]])
			state.target=state.goal
		"jewelry":
			for i in 3:
				var target:=r.randi_range(0,3)
				state.sequence.append(target);state.symbols.append((target+r.randi_range(1,3))%4)
			state.target=state.symbols.size()
		"pawn":
			state.symbols=[0,1,2,3];_shuffle(state.symbols,r)
			state.sequence=_symbols_sequence(r,3);state.target=state.sequence.size();state.phase="reveal"
		"bank":
			state.symbols=[0,0,1,1,2,2,3,3];_shuffle(state.symbols,r)
			state.target=4;state.matched=[];state.open=[]
	return state

func _current_challenge()->Dictionary:
	if tier=="bank":return bank_challenge
	if index>=0 and index<challenges.size():return challenges[index]
	return {}

func _tile(id:int,label:String,symbol:int,selected:bool=false,disabled:bool=false)->Dictionary:
	return {"id":id,"label":label,"symbol":symbol,"selected":selected,"disabled":disabled}

## A read-only projection of ONLY what the player has discovered. Hidden
## bank symbols and the memorized pawn sequence are not leaked after reveal.
func challenge_view()->Dictionary:
	var state:=_current_challenge()
	if state.is_empty():return {}
	var instructions:Dictionary={
		"generic":["Symbol Match","Find both copies of the target symbol."],
		"convenience":["Quick Pattern","Tap the symbols in the displayed order."],
		"warehouse":["Number Balance","Choose numbers whose total equals the goal."],
		"jewelry":["Shape Alignment","Turn each shape until it matches its shown orientation."],
		"pawn":["Memory Pattern","Study the symbols, choose Ready, then repeat the sequence."],
		"bank":["Pair Match","Reveal two shapes at a time and match all four pairs."]}
	var labels:Array=instructions[tier]
	var phase:String=state.phase
	var complete:=bool(state.done)
	var tiles:Array[Dictionary]=[]
	for i in state.symbols.size():
		var symbol:int=state.symbols[i]
		var selected:bool=i in state.selected
		var disabled:=complete or not live() or challenge_actions>=MAX_CHALLENGE_ACTIONS
		var label:String=SYMBOLS[symbol] if tier!="warehouse" else str(symbol)
		if tier=="warehouse":symbol=-1
		match tier:
			"generic":disabled=disabled or selected
			"jewelry":
				label="Shape %d · target %d"%[i+1,int(state.sequence[i])+1]
				selected=symbol==int(state.sequence[i]);disabled=disabled or selected
			"pawn":disabled=disabled or phase=="reveal"
			"bank":
				var matched:bool=i in state.matched
				selected=matched or i in state.open
				disabled=disabled or matched or (state.open.size()==1 and selected)
				if not selected:symbol=-1;label="Tile %d"%[i+1]
		tiles.append(_tile(i,label,symbol,selected,disabled))
	if tier=="pawn" and phase=="reveal" and not complete:tiles.append(_tile(6,"Ready",-1))
	var sequence:Array=state.sequence.duplicate() if tier!="pawn" or phase=="reveal" else []
	return {"kind":tier,"title":labels[0],"instruction":labels[1],"tiles":tiles,"progress":int(state.progress),"target":int(state.target),"hint":str(state.hint),"phase":"complete" if complete else phase,"sequence":sequence,"value":int(state.value),"goal":int(state.goal)}

func _wrong(state:Dictionary,message:String)->void:
	state.hint=message
	var penalty:=minf(WRONG_PENALTY_SECONDS,maxf(0.0,MAX_CHALLENGE_PENALTY_SECONDS-challenge_penalty))
	challenge_penalty+=penalty
	remaining=maxf(0.0,remaining-penalty)

func _finish_challenge(state:Dictionary)->void:
	state.done=true;state.hint="Complete! Collection is open."
	if tier=="bank":unlocked=true
	else:stations[index].hits=0

func challenge(tile_id:int)->bool:
	if not live() or challenge_actions>=MAX_CHALLENGE_ACTIONS:return false
	var state:=_current_challenge()
	if state.is_empty() or bool(state.done):return false
	# Validate the exact public tile availability before mutating anything.
	var valid:=false
	for tile in challenge_view().tiles:
		if int(tile.id)==tile_id and not bool(tile.disabled):valid=true;break
	if not valid:return false
	challenge_actions+=1
	state.hint=""
	if tier=="pawn" and tile_id==6:
		state.phase="input";state.progress=0;state.hint="Repeat the pattern."
		return true
	var symbol:int=state.symbols[tile_id]
	match tier:
		"generic":
			if symbol==int(state.sequence[0]):state.selected.append(tile_id);state.progress=state.selected.size()
			else:_wrong(state,"Find the two matching shapes.")
		"convenience","pawn":
			if symbol==int(state.sequence[state.progress]):state.progress=int(state.progress)+1
			else:
				state.progress=0
				if tier=="pawn":state.phase="reveal"
				_wrong(state,"Try the pattern again.")
		"warehouse":
			if tile_id in state.selected:state.selected.erase(tile_id);state.value=int(state.value)-symbol
			else:state.selected.append(tile_id);state.value=int(state.value)+symbol
			if int(state.value)>int(state.goal):
				state.selected.clear();state.value=0;_wrong(state,"Total too high. Choose a new combination.")
			state.progress=state.value
		"jewelry":
			state.symbols[tile_id]=(symbol+1)%4
			var aligned:=0
			for i in state.symbols.size():
				if state.symbols[i]==state.sequence[i]:aligned+=1
			state.progress=aligned
		"bank":
			if state.open.size()==2:state.open.clear()
			state.open.append(tile_id)
			if state.open.size()==2:
				if state.symbols[state.open[0]]==state.symbols[state.open[1]]:
					state.matched.append_array(state.open);state.open.clear();state.progress=int(state.matched.size()/2)
				else:_wrong(state,"Different shapes. Remember them and try another pair.")
	if int(state.progress)>=int(state.target):_finish_challenge(state)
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
		"challenge":
			return value is int and challenge(value)
		"rotate","interact":
			return false
		"collect":
			return value is String and value.length()<=16 and collect(value)
		"discard":
			return value is String and value.length()<=16 and discard(value)
	return false

func finish() -> float:
	if ended:return 0.0
	ended=true
	return fraction()
