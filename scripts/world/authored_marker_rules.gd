extends RefCounted
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
## Canonical map marker schema. Existing saved landmarks with no properties
## remain valid; playable marker types acquire typed optional links.
const TYPES=["player_spawn","home","garage","dealership","mission","fast_travel",
	"traffic_spawn","arrested_spawn","fuel","checkpoint","race_start","finish","contract","contract_dropoff","contract_contact","robbery_target","custom"]
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const Contracts=preload("res://scripts/world/driving_contract_rules.gd")
const GARAGE_TIERS=["starter","street","performance","underground","headquarters"]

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
	if not valid_interaction_area(properties):return false
	if not ObjectiveLayer.valid_layer(properties.get("road_layer",0)):return false
	if int(properties.get("road_layer",0))!=0 and kind not in ObjectiveLayer.MARKER_TYPES:return false
	if properties.has("speed_gate_mph"):
		var speed:Variant=properties.speed_gate_mph
		if kind!="custom" or typeof(speed) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(speed)) or float(speed)!=floorf(speed) or speed<20 or speed>250:return false
	if properties.has("description") and (not properties.description is String or str(properties.description).length()>500):return false
	for field in ["race_id","dealer_id","required_race"]:
		if properties.has(field):
			if not properties[field] is String or str(properties[field]).length()>100:return false
	if properties.has("dealer_inventory") and (kind!="dealership" or not str(properties.get("dealer_id","")).is_empty() or not valid_inventory(properties.dealer_inventory)):return false
	if properties.has("enabled") and typeof(properties.enabled)!=TYPE_BOOL:return false
	if properties.has("garage_requires_purchase") and (kind!="garage" or typeof(properties.garage_requires_purchase)!=TYPE_BOOL):return false
	if properties.has("garage_tier") and (kind!="garage" or not properties.garage_tier is String or properties.garage_tier not in GARAGE_TIERS):return false
	if properties.has("garage_default") and (kind!="garage" or typeof(properties.garage_default)!=TYPE_BOOL):return false
	if properties.has("garage_required_level"):
		var level: Variant=properties.garage_required_level
		if kind!="garage" or typeof(level) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(level)) or float(level)!=floorf(float(level)) or float(level)<1 or float(level)>100:return false
	if bool(properties.get("garage_default",false)) and (not bool(properties.get("enabled",true)) or bool(properties.get("garage_requires_purchase",false)) or properties.has("garage_price") or int(properties.get("garage_required_level",1))!=1 or not str(properties.get("required_race","")).is_empty()):return false
	if bool(properties.get("garage_requires_purchase",false)) and not properties.has("garage_price"):return false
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
	var default_garages:=0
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
		if str(marker.type)=="garage" and bool(info.get("garage_default",false)):default_garages+=1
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
	return spawns<=1 and default_garages<=1

static func unlocked(marker: Dictionary,economy: Object,world_id: String) -> bool:
	var required: String=str(marker.get("properties",{}).get("required_race",""))
	if not required.is_empty() and economy!=null and economy.completed_event_count(EventRules.event_key(world_id,required))<=0:return false
	if str(marker.get("type",""))=="garage":
		var info: Dictionary=marker.get("properties",{})
		# Legacy free facilities do not need a purchase identity.
		if not bool(info.get("garage_requires_purchase",false)) and int(info.get("garage_required_level",1))==1:return true
		if is_instance_valid(economy) and economy.has_method("garage_status"):return str(economy.call("garage_status",world_id,marker))=="owned"
		return not bool(marker.get("properties",{}).get("garage_requires_purchase",false)) and int(marker.get("properties",{}).get("garage_required_level",1))<=1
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
	if marker.get("properties",{}).has("interaction_shape"):
		result.append(interaction_radius_m(marker))
		return result
	if kind in ["contract_dropoff","robbery_target"]:
		var field: String="destination_marker_id" if kind=="contract_dropoff" else "robbery_marker_id"
		for source in markers:
			var properties: Dictionary=source.get("properties",{})
			var offers: Array=properties.get("offers",[])
			if str(source.get("type",""))=="contract":offers=[properties]
			for offer in offers:
				if kind=="robbery_target":
					if not Contracts.robbery_target_ids(offer).has(str(marker.get("id",""))):continue
				elif str(offer.get(field,""))!=str(marker.get("id","")):continue
				var radius:=Contracts.configured_arrival_radius(offer)
				if not result.has(radius):result.append(radius)
		result.sort()
		return result
	result.append(interaction_radius_m(marker))
	return result

## Independent interaction geometry. Offsets are metres relative to the marker
## (not screen pixels); legacy markers continue to use their existing radius.
static func valid_interaction_area(info: Dictionary) -> bool:
	var shape:=str(info.get("interaction_shape","circle"))
	if shape not in ["circle","square","custom"]:return false
	if shape!="custom":return true
	var raw: Variant=info.get("interaction_points",[])
	if not raw is Array or raw.size()<3 or raw.size()>64:return false
	var polygon:=PackedVector2Array()
	for p in raw:
		if not p is Array or p.size()!=2:return false
		if typeof(p[0]) not in [TYPE_INT,TYPE_FLOAT] or typeof(p[1]) not in [TYPE_INT,TYPE_FLOAT]:return false
		var v:=Vector2(float(p[0]),float(p[1]))
		if not v.is_finite() or absf(v.x)>200.0 or absf(v.y)>200.0:return false
		polygon.append(v)
	for i in polygon.size():
		var a:=polygon[i]
		var b:=polygon[(i+1)%polygon.size()]
		if a.distance_to(b)<.1:return false
		for j in range(i+2,polygon.size()):
			if i==0 and j==polygon.size()-1:continue
			if Geometry2D.segment_intersects_segment(a,b,polygon[j],polygon[(j+1)%polygon.size()])!=null:return false
	return not Geometry2D.triangulate_polygon(polygon).is_empty()

static func interaction_polygon(marker: Dictionary, radius_override: float=-1.0) -> PackedVector2Array:
	var info: Dictionary=marker.get("properties",{})
	var shape:=str(info.get("interaction_shape","circle"))
	var result:=PackedVector2Array()
	if shape=="custom" and valid_interaction_area(info):
		for p in info.interaction_points:result.append(Vector2(float(p[0]),float(p[1])))
	elif shape=="square":
		var r:=interaction_radius_m(marker)
		result=PackedVector2Array([Vector2(-r,-r),Vector2(r,-r),Vector2(r,r),Vector2(-r,r)])
	return result

static func contains_interaction(marker: Dictionary, at_m: Vector2, legacy_radius: float=-1.0) -> bool:
	var local:=at_m-Vector2(float(marker.get("x",0)),float(marker.get("y",0)))
	var polygon:=interaction_polygon(marker)
	if not polygon.is_empty():return Geometry2D.is_point_in_polygon(local,polygon)
	var radius:=interaction_radius_m(marker) if legacy_radius<0.0 or marker.get("properties",{}).has("interaction_shape") else legacy_radius
	return local.length_squared()<=radius*radius


## Both the dialog and the inline inspector use exactly the same shape fields.
static func area_properties(info: Dictionary,shape: String,size_m: float) -> Dictionary:
	var result:=info.duplicate(true)
	var r:=clampf(size_m,4.0,50.0)
	if shape=="custom":
		if str(info.get("interaction_shape",""))!="custom" or not valid_interaction_area(info):
			result["interaction_points"]=[[-r,-r],[r,-r],[r,r],[-r,r]]
		result.erase("radius_m")
	else:
		result.erase("interaction_points")
		result["radius_m"]=r
	result["interaction_shape"]=shape
	return result

## Metre-space footprint used by the editor; an empty polygon means circle.
static func supports_interaction_area(marker: Dictionary) -> bool:
	return not marker.is_empty() and str(marker.get("type","")) not in ["player_spawn","home","traffic_spawn","arrested_spawn"]
