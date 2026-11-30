extends RefCounted
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
## Canonical map marker schema. Existing saved landmarks with no properties
## remain valid; playable marker types acquire typed optional links.
const TYPES=["player_spawn","home","garage","dealership","mission","fast_travel",
	"traffic_spawn","arrested_spawn","fuel","checkpoint","race_start","finish","contract","contract_dropoff","contract_contact","robbery_target","custom"]
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const Contracts=preload("res://scripts/world/driving_contract_rules.gd")

static func valid_inventory(value: Variant) -> bool:
	if not value is Array or value.size()>1000:return false
	var seen: Dictionary={}
	for id in value:
		if not id is String or id.is_empty() or id.length()>100 or seen.has(id):return false
		seen[id]=true
	return true

static func valid(marker: Dictionary) -> bool:
	var kind: String=str(marker.get("type",""))
	if kind not in TYPES:return false
	if str(marker.get("name","")).length()>120:return false
	var properties: Variant=marker.get("properties",{})
	if not properties is Dictionary:return false
	if str(properties.get("editor_shape","circle")) not in ["circle","square","diamond","triangle","cross"]:return false
	if not ObjectiveLayer.valid_layer(properties.get("road_layer",0)):return false
	if int(properties.get("road_layer",0))!=0 and kind not in ObjectiveLayer.MARKER_TYPES:return false
	if properties.has("description") and (not properties.description is String or str(properties.description).length()>500):return false
	for field in ["race_id","dealer_id","required_race"]:
		if properties.has(field):
			if not properties[field] is String or str(properties[field]).length()>100:return false
	if properties.has("dealer_inventory") and (kind!="dealership" or not str(properties.get("dealer_id","")).is_empty() or not valid_inventory(properties.dealer_inventory)):return false
	if properties.has("enabled") and typeof(properties.enabled)!=TYPE_BOOL:return false
	if properties.has("garage_requires_purchase") and (kind!="garage" or typeof(properties.garage_requires_purchase)!=TYPE_BOOL):return false
	if properties.has("garage_price"):
		var price: Variant = properties.garage_price
		if kind!="garage" or typeof(price) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(price)) or float(price)!=floorf(float(price)) or float(price)<1 or float(price)>1000000000:return false
	if properties.has("contract_kind"):
		if not properties.contract_kind is String or not Contracts.valid_kind(str(properties.contract_kind)):return false
	if properties.has("contact_style") and str(properties.contact_style) not in ["street","business","mechanic","casual","racing"]:return false
	for pair in [["contact_role",60],["contact_greeting",180],["contact_bio",240]]:
		var field: String = str(pair[0])
		if properties.has(field) and (not properties[field] is String or str(properties[field]).length()>int(pair[1])):return false
	if properties.has("offers") and (kind != "contract_contact" or not properties.offers is Array or properties.offers.size()>Contracts.MAX_OFFERS):
		return false
	if properties.has("destination_marker_id"):
		if not properties.destination_marker_id is String or str(properties.destination_marker_id).length()>100:return false
	if properties.has("radius_m"):
		var distance: Variant=properties.radius_m
		if typeof(distance) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(distance)) or \
				float(distance)<4.0 or float(distance)>50.0:return false
	if properties.has("traffic_weight"):
		var weight: Variant=properties.traffic_weight
		if typeof(weight) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(weight)) or \
				float(weight)!=floorf(float(weight)) or float(weight)<1 or float(weight)>10:return false
	return true

static func valid_links(markers: Array,races: Array,dealers: Array) -> bool:
	var event_ids: Dictionary={}
	for race in races:event_ids[str(race.get("id",""))]=true
	var dealer_ids: Dictionary={}
	for dealer in dealers:dealer_ids[str(dealer.get("id",""))]=true
	var spawns:=0
	var by_id: Dictionary={}
	for marker in markers:
		if not marker is Dictionary:return false
		var id:=str(marker.get("id",""))
		if id.is_empty() or by_id.has(id):return false
		by_id[id]=marker
	for marker in markers:
		if not marker is Dictionary or not valid(marker):return false
		if str(marker.type)=="player_spawn":spawns+=1
		var info: Dictionary=marker.get("properties",{})
		for name in ["race_id","required_race"]:
			if not str(info.get(name,"")).is_empty() and not event_ids.has(str(info[name])):return false
		if not str(info.get("dealer_id","")).is_empty() and not dealer_ids.has(str(info.dealer_id)):return false
		if str(marker.type)=="contract_contact":
			if not Contracts.valid_contact(marker,by_id):return false
			for offer in info.get("offers",[]):
				var prerequisite:=str(offer.get("required_race_id",""))
				if not prerequisite.is_empty() and not event_ids.has(prerequisite):return false
		if str(marker.type)=="contract":
			var destination_id:=str(info.get("destination_marker_id",""))
			if not destination_id.is_empty():
				if not by_id.has(destination_id) or not Contracts.valid_link(marker,by_id[destination_id]):return false
	return spawns<=1

static func unlocked(marker: Dictionary,economy: Object,world_id: String) -> bool:
	var required: String=str(marker.get("properties",{}).get("required_race",""))
	if not required.is_empty() and economy!=null and economy.completed_event_count(EventRules.event_key(world_id,required))<=0:return false
	if str(marker.get("type",""))=="garage" and bool(marker.get("properties",{}).get("garage_requires_purchase",false)):
		return is_instance_valid(economy) and economy.has_method("owns_garage") and bool(economy.call("owns_garage",world_id,str(marker.get("id",""))))
	return true


## The same radius used by the marker prompt and editor preview.
static func interaction_radius_m(marker: Dictionary) -> float:
	return float(marker.get("properties",{}).get("radius_m",12.0))


## Contract arrival distance belongs to the offer, not the destination
## marker. Show every distinct configured range if several offers use it.
static func interaction_ranges(marker: Dictionary, markers: Array) -> Array[float]:
	var result: Array[float]=[]
	var kind:=str(marker.get("type",""))
	if kind in ["player_spawn","home","traffic_spawn","arrested_spawn"]:return result
	if kind in ["contract_dropoff","robbery_target"]:
		var field: String="destination_marker_id" if kind=="contract_dropoff" else "robbery_marker_id"
		for source in markers:
			var properties: Dictionary=source.get("properties",{})
			var offers: Array=properties.get("offers",[])
			if str(source.get("type",""))=="contract":offers=[properties]
			for offer in offers:
				if str(offer.get(field,""))!=str(marker.get("id","")):continue
				var radius:=Contracts.configured_arrival_radius(offer)
				if not result.has(radius):result.append(radius)
		result.sort()
		return result
	result.append(interaction_radius_m(marker))
	return result
