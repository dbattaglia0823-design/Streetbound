extends SceneTree
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Preview=preload("res://scripts/vehicle/upgrade_preview_stats.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func _config(part:Dictionary={})->VehicleConfig:
	var c:=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	var equipped:Array[Dictionary]=[]
	if not part.is_empty():equipped.append(part)
	Parts.apply_to_config(c,equipped)
	return c
func _by_key(rows:Array[Dictionary])->Dictionary:
	var result:Dictionary={}
	for row in rows:result[row.key]=row
	return result
func _run()->void:
	var stock:=_config()
	var changed:=stock.duplicate(true) as VehicleConfig
	check("identical_or_cosmetic_preview_has_no_performance_rows",Preview.changed_rows(stock,changed).is_empty())
	changed.tire_tread_style="drift"
	check("cosmetic_tread_does_not_create_fake_performance_effect",Preview.changed_rows(stock,changed).is_empty())
	changed=stock.duplicate(true) as VehicleConfig
	changed.engine_power_kw+=.0003
	var tiny:=_by_key(Preview.changed_rows(stock,changed))
	check("real_change_below_rounded_rating_visible_at_sufficient_precision",tiny.has("engine_power_kw") and not tiny.has("speed") and tiny.engine_power_kw.before!=tiny.engine_power_kw.after and tiny.engine_power_kw.direction==1,tiny)
	var power:=_by_key(Preview.changed_rows(stock,_config(Parts.get_part("engine-high-rpm-legendary"))))
	check("engine_only_shows_power_torque_redline_and_affected_estimates",power.has("engine_power_kw") and power.has("engine_torque_nm") and power.has("redline_rpm") and not power.has("mass_kg") and not power.has("tire_grip"),power.keys())
	var gears:=_by_key(Preview.changed_rows(stock,_config(Parts.get_part("transmission-street-common"))))
	check("gearbox_effects_remain_when_rating_unchanged",gears.has("auto_shift_duration") or gears.has("shift_duration"),gears.keys())
	var drift:=_by_key(Preview.changed_rows(stock,_config(Parts.get_part("suspension-drift-common"))))
	check("handling_tradeoff_not_painted_as_universal_gain",drift.has("rear_grip_balance") and drift.rear_grip_balance.direction==0 and drift.has("handbrake_rotation_boost"),drift.keys())
	var tire:=_by_key(Preview.changed_rows(stock,_config(Parts.get_part("tires-grip-common"))))
	check("derived_braking_bonus_is_visible_if_changed",tire.has("tire_braking_bonus"),tire.keys())
	var maximum:=0
	var unique:=true
	var correct:=true
	var groups:Dictionary={}
	for part in Parts.all().values():
		if not groups.has(part.slot):groups[part.slot]=[stock]
		groups[part.slot].append(_config(part))
	for group in groups.values():
		for a in group:
			for b in group:
				var rows=Preview.changed_rows(a,b)
				var rating_a:Dictionary=Stats.measure(a).ratings
				var rating_b:Dictionary=Stats.measure(b).ratings
				var seen:Dictionary={}
				maximum=maxi(maximum,rows.size())
				for row in rows:
					unique=unique and not seen.has(row.key) and row.before!=row.after
					seen[row.key]=true
					if row.rating:correct=correct and rating_a[row.key]!=rating_b[row.key]
				for key in Stats.KEYS:correct=correct and seen.has(key)==(rating_a[key]!=rating_b[key])
	check("all_same_slot_replacements_have_unique_affected_rows_only",unique and correct)
	check("all_catalog_replacements_fit_two_column_no_scroll_grid",maximum<=18,maximum)
	quit(1 if failures else 0)
