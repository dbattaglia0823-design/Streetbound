extends RefCounted
## Stock, price-independent classification. The fixed thresholds intentionally
## do not depend on fleet size, ownership, upgrades or body style.
const CLASSES := ["E", "D", "C", "B", "A", "S"]
const THRESHOLDS := [100, 150, 220, 320, 450]
const MAX_SELECTION := 512

static func score(entry: Dictionary) -> int:
	var tonnes := maxf(float(entry.get("mass_kg", 0.0)) / 1000.0, 0.001)
	var power := float(entry.get("power_kw", 0.0)) / tonnes
	var torque := float(entry.get("torque_nm", 0.0)) / tonnes
	var grip := float(entry.get("tire_grip", 1.0))
	var braking := float(entry.get("brake_force_n", 0.0)) / (tonnes * 1000.0)
	return maxi(0, roundi(0.60 * power + 0.15 * torque + 80.0 * (grip - 1.0) + 5.0 * (braking - 8.0)))

static func class_for_score(points: int) -> String:
	var band := 0
	for threshold in THRESHOLDS:
		if points >= threshold:
			band += 1
	return CLASSES[band]

static func class_for(entry: Dictionary) -> String:
	return class_for_score(score(entry))

static func caption(entry: Dictionary) -> String:
	return "[%s] %s" % [class_for(entry), str(entry.get("display_name", entry.get("id", "")))]

static func sorted_roster(entries: Array[Dictionary]) -> Array[Dictionary]:
	var result := entries.duplicate()
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := CLASSES.find(class_for(a))
		var cb := CLASSES.find(class_for(b))
		if ca != cb:
			return ca < cb
		var order := str(a.get("display_name", "")).nocasecmp_to(str(b.get("display_name", "")))
		return order < 0 if order != 0 else str(a.get("id", "")) < str(b.get("id", "")))
	return result

static func ids_in_class(entries: Array[Dictionary], band: String) -> Array[String]:
	var result: Array[String] = []
	for entry in entries:
		if class_for(entry) == band:
			var id := str(entry.get("id", ""))
			if not id.is_empty() and not result.has(id):
				result.append(id)
	return result

static func filter_option() -> OptionButton:
	var option := OptionButton.new()
	option.add_item("All classes")
	option.set_item_metadata(0, "")
	for band in CLASSES:
		option.add_item("Class " + band)
		option.set_item_metadata(option.item_count - 1, band)
	option.select(0)
	return option

static func matches(entry: Dictionary, option: OptionButton) -> bool:
	var band := str(option.get_selected_metadata()) if is_instance_valid(option) else ""
	return band.is_empty() or class_for(entry) == band
