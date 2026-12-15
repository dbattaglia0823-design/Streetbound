extends SceneTree
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
func _initialize() -> void:
	var id := "engine-street-common"
	var base := Parts.get_part(id)
	var old := Parts.resolve_item({"uid":"up-1","template":id})
	assert(old.modifiers == base.modifiers)
	var item := Parts.make_item(id,"up-2","test-run-0001")
	var rolled := Parts.resolve_item(item)
	assert(rolled == Parts.resolve_item(Parts.normalize_item(item)))
	assert(rolled.modifiers != base.modifiers)
	for key in base.modifiers:
		var v := float(base.modifiers[key])
		assert(float(rolled.modifiers[key]) >= minf(v*0.8,v*1.2)-0.000001)
		assert(float(rolled.modifiers[key]) <= maxf(v*0.8,v*1.2)+0.000001)
	var second := Parts.resolve_item(Parts.make_item(id,"up-3","test-run-0002"))
	assert(second.modifiers != rolled.modifiers)
	assert(Parts.resolve_item({"uid":"up-2","template":id,"roll_seed":-1,"roll_version":1}).modifiers == base.modifiers)
	var economy := Ownership.new(false)
	economy.upgrade_inventory.append(item)
	economy.upgrade_loadouts[economy.active_id] = {"engine":"up-2"}
	assert(economy.installed_templates(economy.active_id)[0].modifiers == rolled.modifiers)
	print("Rolled loot inventory checks passed")
	quit()
