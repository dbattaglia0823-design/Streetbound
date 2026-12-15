extends SceneTree
const Classes = preload("res://scripts/vehicle/vehicle_performance_class.gd")
var failures := 0

func check(condition: bool, title: String) -> void:
	print(("PASS " if condition else "FAIL ") + title)
	if not condition:
		failures += 1

func _initialize() -> void:
	var cars: Array[Dictionary] = []
	for path in ["res://data/player_vehicle_catalog.json","res://data/player_vehicle_additions.json"]:
		var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for car in parsed.vehicles:
			cars.append(car)
	var buckets := {}
	for band in Classes.CLASSES:
		buckets[band] = Classes.ids_in_class(cars,band)
		check(not buckets[band].is_empty(),"class "+band+" populated")
		print("CLASS ",band,": ",buckets[band].size())
	var seen := {}
	for band in buckets:
		for id in buckets[band]:
			seen[id] = int(seen.get(id,0))+1
	check(cars.size()==256 and seen.size()==cars.size() and not seen.values().any(func(n):return n!=1),"every vehicle exactly one class")
	check(Classes.class_for_score(99)=="E" and Classes.class_for_score(100)=="D" and Classes.class_for_score(149)=="D" and Classes.class_for_score(150)=="C" and Classes.class_for_score(220)=="B" and Classes.class_for_score(320)=="A" and Classes.class_for_score(450)=="S","fixed score boundaries")
	var base: Dictionary = cars[0].duplicate(true)
	var original := Classes.score(base)
	base.price_usd = 999999999
	base.kind = "hyper"
	check(Classes.score(base)==original,"price and body type not used")
	base.power_kw *= 2
	check(Classes.score(base)>original,"power increases score")
	var sorted := Classes.sorted_roster(cars)
	var previous := -1
	var ordered := true
	for car in sorted:
		var rank := Classes.CLASSES.find(Classes.class_for(car))
		ordered = ordered and rank >= previous
		previous = rank
	check(ordered and sorted.size()==cars.size(),"class grouping complete")
	var picker := Classes.filter_option()
	picker.select(6)
	check(Classes.matches(sorted.back(),picker) and not Classes.matches(sorted.front(),picker),"class filter")
	picker.free()
	print("VEHICLE PERFORMANCE CLASSES: " + ("PASS" if failures==0 else "FAIL"))
	quit(failures)
