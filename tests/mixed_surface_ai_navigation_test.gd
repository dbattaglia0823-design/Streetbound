extends SceneTree
## Same authored-style ground geometry and input controller on dry and
## mixed surfaces. No transforms/velocity assignments once body launches.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
class ContactFixture extends Node:
	var kind:String="ASPHALT"
	var split_x:=236.0
	var rain:=0.0
	var contact_queries:=0
	func surface_at(p:Vector2)->Dictionary:
		contact_queries+=1
		return Coast.road_contact(kind if p.x/20.0>=split_x else "ASPHALT")
	func get_rain_intensity()->float:return rain
var failures:Array[String]=[]
var rows:Array[Dictionary]=[]
var baseline:=false
func _initialize()->void:call_deferred("_run")
func check(label:String,pass_:bool,details:Variant="")->void:
	print("%s %s %s"%["PASS" if pass_ else "FAIL",label,str(details)])
	if not pass_:failures.append(label)
func route_points()->PackedVector2Array:
	var points:=PackedVector2Array([Vector2(100,100),Vector2(250,100)])
	for i in range(1,19):
		var angle:=(-90.0+float(i)*5.0)
		points.append(Vector2(250,122)+Vector2.from_angle(deg_to_rad(angle))*22.0)
	points.append(Vector2(272,220))
	return points
func trace(kind:String)->Dictionary:
	var world:=ContactFixture.new()
	world.kind=kind
	root.add_child(world)
	var car:VehicleController2D=Vehicle.instantiate()
	car.external_input=true
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.surface_provider=world
	root.add_child(car)
	var route:=route_points()
	var guide:=Navigation.new()
	guide.setup(route,false)
	if guide.has_method("set_ground_surface_provider"):guide.set_ground_surface_provider(world)
	Grid.teleport(car,Grid.pose(route[0],Vector2.RIGHT))
	await physics_frame
	guide.update_envelope(car)
	var pre_curve:float=guide.allowed_speed_at(132.0)
	var corner:float=guide.allowed_speed_at(165.0)
	var driver:Node=Driver.new()
	driver.reaction_seconds=0.0;driver.pace=.88;driver.throttle_limit=.9;driver.cruise_speed_mps=35.0
	root.add_child(driver)
	driver.setup_navigation(car,guide)
	var private_guide:bool=driver.navigation!=guide
	driver.launch()
	var was_loose:=false
	var entry_speed:float=0.0
	var peak_deviation:=0.0
	var speed_near_bend:=0.0
	var clocks:=0
	var completed:=false
	for frame in 7200:
		await physics_frame
		var p:Vector2=car.global_position/20.0
		var station:float=guide.station_at(p)
		if not was_loose and p.x>=world.split_x:
			was_loose=true
			entry_speed=car.linear_velocity.length()
		if station>=130 and station<=195:
			peak_deviation=maxf(peak_deviation,p.distance_to(guide.point_at(station)))
		if station>=150 and station<=178:
			speed_near_bend=maxf(speed_near_bend,car.linear_velocity.length())
		clocks+=1
		if p.distance_to(route[-1])<5.0:
			completed=true;break
		if not p.is_finite():break
		if p.x<0 or p.x>500 or p.y<0 or p.y>500:break
	driver.stop()
	var result:Dictionary={"material":kind,"pre_curve_cap":pre_curve,"curve_cap":corner,"entry_speed":entry_speed,"peak_bend_speed":speed_near_bend,"max_bend_cross_track_m":peak_deviation,"completed":completed,"seconds":float(clocks)/120.0,"private_envelope":private_guide,"position":str(car.global_position/20.0)}
	rows.append(result)
	driver.queue_free();car.queue_free();world.queue_free()
	await process_frame
	return result
func test_private_cache_and_weather()->void:
	var world:=ContactFixture.new()
	world.kind="DIRT"
	root.add_child(world)
	var car:VehicleController2D=Vehicle.instantiate()
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.surface_provider=world
	root.add_child(car)
	car.set_physics_process(false)
	await physics_frame
	var guide:=Navigation.new()
	guide.setup(route_points(),false)
	guide.set_ground_surface_provider(world)
	var queries_before:int=world.contact_queries
	guide.update_envelope(car)
	var dry_cap:float=guide.allowed_speed_at(165.0)
	var copy:RefCounted=guide.driver_copy()
	car.config.dirt_contact=1.35
	copy.update_envelope(car)
	check("different_tuned_car_does_not_overwrite_original_envelope",copy.allowed_speed_at(165.0)>dry_cap and is_equal_approx(guide.allowed_speed_at(165.0),dry_cap),[dry_cap,copy.allowed_speed_at(165.0)])
	var tuned_cap:float=copy.allowed_speed_at(165.0)
	# No repeated material map scan, even when another car's parts differ.
	for tick in 12:copy.update_envelope(car)
	check("route_contact_cache_avoids_resampling_geometry_per_tick",world.contact_queries==queries_before,[world.contact_queries,queries_before])
	world.rain=1.0
	for tick in 121:await physics_frame
	copy.update_envelope(car)
	check("future_weather_refreshes_braking_envelope",copy.allowed_speed_at(165.0)<tuned_cap,[tuned_cap,copy.allowed_speed_at(165.0)])
	var copied_size:int=copy.points_m.size()
	guide.setup(PackedVector2Array([Vector2(0,0),Vector2(10,10)]),false)
	check("copy_geometry_survives_original_guide_reset",copy.points_m.size()==copied_size,copied_size)
	# No ground route provider is set on elevated or unverifiable routes.
	# They deliberately continue to use the known live layer's contact.
	var fallback:=Navigation.new()
	fallback.setup(route_points(),false)
	car.surface_grip=.4
	fallback.update_envelope(car)
	check("unverified_layer_envelope_uses_live_contact_not_xy_map",fallback.allowed_speed_at(165.0)<dry_cap,[fallback.allowed_speed_at(165.0),dry_cap])
	car.queue_free();world.queue_free()
	await process_frame
func _run()->void:
	baseline="baseline" in OS.get_cmdline_user_args()
	var dry:Dictionary=await trace("ASPHALT")
	check("dry_reference_completes",dry.completed,dry)
	for kind in ["GRAVEL","DIRT","SAND"]:
		var row:Dictionary=await trace(kind)
		check(kind+"/finite_actual_trace",is_finite(float(row.entry_speed)) and float(row.max_bend_cross_track_m)<1000,row)
		if not baseline:
			check(kind+"/anticipatory_surface_cap",row.pre_curve_cap<dry.pre_curve_cap and row.curve_cap<dry.curve_cap,[row.pre_curve_cap,row.curve_cap])
			check(kind+"/private_navigation_envelope",row.private_envelope,row.private_envelope)
			check(kind+"/real_driver_brakes_before_material_transition",float(row.entry_speed)<float(dry.entry_speed)-1.0 and float(row.peak_bend_speed)<float(dry.peak_bend_speed)-1.0,[dry.entry_speed,row.entry_speed,dry.peak_bend_speed,row.peak_bend_speed])
			check(kind+"/actual_turn_completed_with_control",row.completed and float(row.max_bend_cross_track_m)<6.0,row)
	if not baseline:
		await test_private_cache_and_weather()
	print("MIXED SURFACE AI MATRIX ",JSON.stringify(rows))
	print("MIXED SURFACE AI: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
