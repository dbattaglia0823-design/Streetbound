extends RefCounted
## Unplaced dealership templates supply art and stable vehicle inventory IDs.
## Only the selected authored map supplies shop positions.
const PATH := "res://data/dealerships.json"
const CATALOG = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const MAX_SHOPS := 64

static func defaults() -> Array[Dictionary]:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var result: Array[Dictionary] = []
	if parsed is Dictionary:
		for raw in parsed.get("shops", []):
			if raw is Dictionary:
				result.append(raw.duplicate(true))
	return result

static func combined(doc: Dictionary = {}) -> Array[Dictionary]:
	var shops: Array[Dictionary]=[]
	for raw in doc.get("dealerships",[]):
		if raw is Dictionary and not str(raw.get("id","")).is_empty() and shops.size()<MAX_SHOPS:
			shops.append(raw.duplicate(true))
	return shops

static func document() -> Dictionary:
	var path:=str(preload("res://scripts/world/world_publication.gd").current().source)
	var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func available_inventory(shop: Dictionary) -> Array[Dictionary]:
	var stock: Array[Dictionary] = []
	var manual := str(shop.get("inventory_mode", "automatic")) == "manual"
	var ids: Dictionary = {}
	if manual:
		for id in shop.get("inventory", []):
			ids[str(id)] = true
	for vehicle in CATALOG.all():
		if (ids.has(str(vehicle.get("id", ""))) if manual else 				str(vehicle.get("dealership_id", "")) == str(shop.get("id", ""))):
			stock.append(vehicle)
	return stock

static func sells(shop: Dictionary, vehicle_id: String) -> bool:
	var car: Dictionary = CATALOG.find_by_id(vehicle_id)
	if car.is_empty():
		return false
	if str(shop.get("inventory_mode", "automatic")) == "manual":
		return vehicle_id in shop.get("inventory", [])
	return str(car.get("dealership_id", "")) == str(shop.get("id", ""))
