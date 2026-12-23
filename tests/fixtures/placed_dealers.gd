extends RefCounted
## Explicit current-world test dealerships, no retired geography.

static func _find_fixture_site(manager: Node,template: Dictionary,prior: Array[Dictionary]) -> Dictionary:
	var world=manager.world
	for road in world.data.roads:
		if str(road.get("surface",""))!="ASPHALT" or str(road.get("kind","")) not in ["local","arterial"]:continue
		var pts: Array=road.points
		for index in range(1,pts.size()-1,6):
			var p:=Vector2(pts[index][0],pts[index][1])
			var tangent: Vector2=(Vector2(pts[index+1][0],pts[index+1][1])-p).normalized()
			for side in [-1.0,1.0]:
				for offset in [42.0,52.0,62.0]:
					var candidate: Vector2=p+tangent.orthogonal()*side*offset
					if not Rect2(Vector2(40,40),Vector2(world.data.size[0]-80,world.data.size[1]-80)).has_point(candidate):continue
					if prior.any(func(other):return candidate.distance_to(Vector2(other.x,other.y))<110):continue
					var spec:=template.duplicate(true)
					spec["x"]=candidate.x;spec["y"]=candidate.y
					spec["lot_width_m"]=32.0;spec["lot_depth_m"]=20.0
					var resolved: Dictionary=manager._find_clear_site(spec)
					if resolved.is_empty():continue
					return spec
	return {}



static func place_two(world: MorrowCoast,manager: Node) -> Array[Dictionary]:
	var planted: Array[Dictionary]=[]
	for template in preload("res://scripts/world/dealership_config.gd").defaults():
		if str(template.id) not in ["budget","used"]:continue
		var placement: Dictionary=_find_fixture_site(manager,template,planted)
		if not placement.is_empty():planted.append(placement)
	world.data.editor_dealerships=planted
	manager._ready()
	return planted
