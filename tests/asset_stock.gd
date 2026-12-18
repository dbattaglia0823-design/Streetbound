extends SceneTree
## Export the same road grade used by the dealership and race editor.
func _initialize() -> void:
	var ids: Dictionary={}
	for entry in PlayerVehicleCatalog.all():
		var config:=PlayerVehicleCatalog.make_configuration(entry)
		var grade:=UpgradeParts.rating(config)
		ids[entry.id]=[grade["class"],grade.score]
	print("STOCK ",JSON.stringify(ids))
	quit(1 if ids.is_empty() else 0)
