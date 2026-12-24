extends SceneTree
## Phase 3 surface/weather contract; dry behavior, source independent.
const VehicleScene = preload("res://scenes/vehicle.tscn")
const Conditions = preload("res://scripts/world/weather_conditions.gd")
const Dust = preload("res://scripts/visual/driving_dust.gd")
const Crashes = preload("res://scripts/visual/crash_effects.gd")
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const Coast = preload("res://scripts/world/morrow_coast.gd")
const WetVisuals = preload("res://scripts/visual/wet_road_effects.gd")
const RainArt=preload("res://scripts/visual/rain_particle_art.gd")
var failures: Array[String] = []

class Surface extends Node2D:
	var rain_intensity := 0.0
	var road_surface: String="ASPHALT"
	func get_rain_intensity() -> float:
		return rain_intensity
	func surface_at(_p: Vector2) -> Dictionary:
		return Coast.road_contact(road_surface)

func _initialize() -> void:
	call_deferred("run")

func check(label: String, ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:
		failures.append(label)

func check_rain_batch_geometry()->void:
	var batch:=RainArt.StreakBatch.new()
	var tint:=Color(.65,.79,.92,.23)
	var local:=PackedVector2Array([Vector2(-1.4,-31),Vector2(1.4,-31),Vector2(1.4,0),Vector2(-1.4,0)])
	var exact:=true
	# Compare every vertex and color to the old draw_set_transform+
	# draw_texture_rect geometry, including non-axis-aligned streaks.
	for i in 12:
		var tip:=Vector2(10*i,20-i)
		var velocity:=Vector2.DOWN.rotated(float(i)*.37)*350.0
		batch.append(tip,velocity,31.0,2.8,tint)
		var transform:=Transform2D(velocity.angle()-PI*.5,tip)
		for j in 4:
			exact=exact and batch.points[i*4+j].is_equal_approx(transform*local[j]) and batch.colors[i*4+j]==tint
		exact=exact and batch.indices.slice(i*6,i*6+6)==PackedInt32Array([i*4,i*4+1,i*4+2,i*4,i*4+2,i*4+3])
		exact=exact and batch.uvs.slice(i*4,i*4+4)==PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)])
	batch.append(Vector2.ZERO,Vector2.DOWN,31,2.8,Color.TRANSPARENT)
	batch.append(Vector2.ZERO,Vector2.ZERO,31,2.8,tint)
	check("rain_batch_keeps_exact_original_streak_geometry_tint_and_skip_rules",exact and batch.points.size()==48 and batch.indices.size()==72)
	var canvas:=Node2D.new()
	root.add_child(canvas)
	batch.flush(canvas,RainArt.streak_texture())
	check("rain_batch_flush_discards_only_submitted_commands",batch.points.is_empty() and batch.colors.is_empty() and batch.uvs.is_empty() and batch.indices.is_empty())
	canvas.queue_free()

func run() -> void:
	check_rain_batch_geometry()
	var map := Surface.new()
	root.add_child(map)
	check("dry_surface_preserves_original_grip",
		Conditions.grip_multiplier("ASPHALT",0.0)==1.0 and
		Conditions.grip_multiplier("GRAVEL",0.0)==1.0)
	check("wet_asphalt_is_slipperier_but_not_ice",
		Conditions.grip_multiplier("ASPHALT",1.0)<1.0 and
		Conditions.grip_multiplier("ASPHALT",1.0)>.75)
	check("rain_range_is_clamped_and_gravel_not_as_slippery_as_asphalt",
		Conditions.grip_multiplier("ASPHALT",3.0)==Conditions.grip_multiplier("ASPHALT",1.0) and
		Conditions.grip_multiplier("GRAVEL",1.0)>Conditions.grip_multiplier("ASPHALT",1.0))
	check("dry_or_parked_tires_do_not_spray",
		Conditions.spray_strength("ASPHALT",30.0,0.0)==0.0 and
		Conditions.spray_strength("ASPHALT",0.0,1.0)==0.0)
	check("rain_spray_scales_with_speed",
		Conditions.spray_strength("ASPHALT",25.0,.8)>
		Conditions.spray_strength("ASPHALT",9.0,.8))
	check("vehicle_lamp_reflections_are_wet_pavement_only",
		WetVisuals.reflection_opacity(1.0,"ASPHALT")>.2 and
		WetVisuals.reflection_opacity(0.0,"ASPHALT")==0.0 and
		WetVisuals.reflection_opacity(1.0,"GRAVEL")==0.0)
	check("scrape_sparks_do_not_spawn_collision_fragments",
		int(Crashes.impact_profile(24.0,1.5).get("sparks",0))>0 and
		int(Crashes.impact_profile(24.0,1.5).get("glass",1))==0)
	check("high_severity_impacts_can_shatter_body_parts",
		int(Crashes.impact_profile(30.0,18.0).get("glass",0))>0 and
		int(Crashes.impact_profile(30.0,18.0).get("plastic",0))>0)
	var car := VehicleScene.instantiate() as VehicleController2D
	car.surface_provider=map
	car.external_input=true
	root.add_child(car)
	car.set_physics_process(false)
	map.rain_intensity=0.0
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	var dry: float=car.surface_grip
	map.rain_intensity=1.0
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	check("vehicle_uses_provider_wet_grip_at_physics_tick",
		is_equal_approx(dry,1.0) and
		is_equal_approx(car.surface_grip,Conditions.grip_multiplier("ASPHALT",1.0)))
	var baseline: VehicleConfig=car.config.duplicate(true)
	map.rain_intensity=0.0
	for terrain in ["GRAVEL","DIRT","SAND"]:
		map.road_surface=terrain
		car.config=baseline.duplicate(true)
		car.step_vehicle(1.0/120.0,Vector4.ZERO)
		var stock_grip:=car.surface_grip
		var expected: Dictionary=Coast.road_contact(terrain)
		check("reduced_stock_grip_"+terrain,is_equal_approx(stock_grip,float(expected.grip)) and stock_grip<.60)
		var key: String=str(terrain).to_lower()
		Parts.apply_to_config(car.config,[Parts.get_part("tires-"+key+"-legendary"),Parts.get_part("suspension-"+key+"-legendary")])
		car.step_vehicle(1.0/120.0,Vector4.ZERO)
		var tuned:=car.surface_grip
		check("installed_terrain_parts_change_live_contact_"+terrain,tuned>stock_grip and tuned<1.0)
		map.rain_intensity=1.0
		car.step_vehicle(1.0/120.0,Vector4.ZERO)
		check("rain_still_reduces_upgraded_terrain_grip_"+terrain,car.surface_grip<tuned)
		map.rain_intensity=0.0
		map.road_surface="ASPHALT"
		car.step_vehicle(1.0/120.0,Vector4.ZERO)
		check("specialist_parts_trade_paved_grip_"+terrain,car.surface_grip<1.0)
	car.config=baseline
	map.road_surface="ASPHALT"
	map.rain_intensity=1.0
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	var dust: Node2D=car.get_node("DrivingDust")
	car.linear_velocity=Vector2.UP*26.0
	car.wheel_spin=0.0
	car.handbrake=0.0
	for i in 12:
		dust._process(.05)
	check("wet_tires_emit_bounded_spray_without_drifting",
		dust.puffs.size()>0 and dust.puffs.size()<=Dust.MAX_PUFFS and
		dust.puffs.any(func(p: Dictionary): return str(p.get("kind",""))=="water"))
	var layer := Node2D.new()
	layer.set_script(WetVisuals)
	layer.world=map
	layer.focus_vehicle=car
	root.add_child(layer)
	layer._process(.05)
	check("weather_layer_is_world_aligned_and_bounded",
		layer.top_level and layer.drops.size()<=WetVisuals.MAX_DROPS)
	check("reflection_candidates_are_bounded",layer.reflection_cars.size()>0 and layer.reflection_cars.size()<=WetVisuals.MAX_REFLECTION_CARS)
	check("rain_density_scales_with_intensity_and_graphics_setting",WetVisuals.drop_limit(1.0,1.0)==WetVisuals.MAX_DROPS and WetVisuals.drop_limit(.5,.5)==ceili(WetVisuals.MAX_DROPS*.25) and WetVisuals.drop_limit(0.0,1.0)==0)
	for i in 30:layer._process(.05)
	check("rain_particles_have_bounded_depth_and_motion",layer.drops.size()>0 and layer.drops.size()<=WetVisuals.MAX_DROPS and layer.drops.all(func(drop: Dictionary)->bool:return float(drop.depth)>=0.0 and float(drop.depth)<=1.0 and Vector2(drop.velocity).length()>0.0))
	car.road_layer=-1
	layer._process(.05)
	check("tunnel_clears_rain_and_wet_road_overlay",layer.drops.is_empty() and layer.wetness==0.0 and layer.reflection_cars.is_empty())
	car.road_layer=0
	map.rain_intensity=0.0
	layer._process(.05)
	check("clearing_weather_clears_rain_particles",
		layer.drops.is_empty() and layer.reflection_cars.is_empty() and layer.wetness==0.0 and Conditions.rain_at(map)==0.0)
	print("DRIVING PHASE 3 FX: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
