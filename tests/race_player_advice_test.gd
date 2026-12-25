extends SceneTree
## Real stock vehicle contact physics on repeatable dry/wet radius and
## braking traces. Only starting pose/speed are set; ordinary steering,
## throttle and brake commands physically drive each subsequent tick.
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Advice=preload("res://scripts/world/race_player_advice.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
class FlatSurface extends Node:
	var rain:=0.0
	func surface_at(_p:Vector2)->Dictionary:return Coast.road_contact("ASPHALT")
	func get_rain_intensity()->float:return rain
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func setup_car(id:String,wet:float)->Dictionary:
	var world:=FlatSurface.new();world.rain=wet;root.add_child(world)
	var car:VehicleController2D=Vehicle.instantiate()
	car.config=Catalog.make_configuration(Catalog.find_by_id(id))
	car.external_input=true;car.surface_provider=world
	root.add_child(car);car.set_physics_process(false)
	return {"world":world,"car":car}
func circle_points()->PackedVector2Array:
	var points:=PackedVector2Array()
	for i in range(361):points.append(Vector2(100,100)+Vector2.RIGHT.rotated(deg_to_rad(i))*40.0)
	return points
func drive(id:String,wet:float,target:float,expected_safe:bool)->void:
	var setup:=setup_car(id,wet)
	var world:Node=setup.world
	var car:VehicleController2D=setup.car
	var center:=Vector2(100,100);var radius:=40.0
	var points:=circle_points()
	var nav:=Navigation.new();nav.setup(points,true);nav.set_ground_surface_provider(world)
	Grid.teleport(car,Grid.pose(points[0],Vector2.DOWN))
	car.linear_velocity=Vector2.DOWN*target
	var guide:=Advice.new();guide.reset(nav)
	var peak:=0.0;var max_slip:=0.0;var count:=0;var old_red:=0;var new_red:=0;var min_speed:=INF
	var ai_unchanged:=true
	for i in 840:
		await physics_frame
		var at:=car.global_position/20.0
		var radial:=(at-center).normalized()
		var desired:=center+radial.rotated(clampf(car.linear_velocity.length()*.52/radius,.12,.6))*radius
		var forward:=Vector2.UP.rotated(car.rotation)
		var err:=wrapf((desired-at).angle()-forward.angle(),-PI,PI)
		var speed:=car.linear_velocity.length()
		car.step_vehicle(1.0/120.0,Vector4(clampf((target-speed)*.7,0,1),clampf((speed-target)*.6,0,1),clampf(err*3.1,-1,1),0))
		if i%12==0:
			nav.update_envelope(car)
			var ai:=nav.target_speed_mps.duplicate()
			var curves:=nav.curve_speed_mps.duplicate()
			guide.update(car)
			ai_unchanged=ai_unchanged and nav.target_speed_mps==ai and nav.curve_speed_mps==curves
		if i<240:continue
		at=car.global_position/20.0
		var dev:=absf(at.distance_to(center)-radius)
		peak=maxf(peak,dev);max_slip=maxf(max_slip,rad_to_deg(absf(car.slip_angle)));min_speed=minf(min_speed,car.linear_velocity.length())
		var station:=nav.station_at(at)
		count+=1
		if nav.braking_state(station,car.linear_velocity.length())==2:old_red+=1
		if guide.urgency(station,station,car.linear_velocity.length(),Advice.planted_fraction(car))>=1.75:new_red+=1
		if dev>40.0:break
	var old_fraction:=float(old_red)/maxi(1,count)
	var new_fraction:=float(new_red)/maxi(1,count)
	var detail:Dictionary={"model":id,"rain":wet,"target_mps":target,"actual_min_mps":min_speed,"radial_error_m":peak,"slip_deg":max_slip,"old_red_fraction":old_fraction,"new_red_fraction":new_fraction,"old_cap_mps":nav.allowed_speed_at(0.0),"new_cap_mps":guide.allowed_at(0,1.0)}
	check("actual_AI_envelope_unchanged",ai_unchanged)
	if expected_safe:
		check("real_safe_corner_no_false_red",peak<3.0 and max_slip<5.0 and min_speed>target-1.5 and old_fraction>.9 and new_fraction<.05,detail)
	else:
		check("real_overspeed_still_red",peak>5.0 and new_fraction>.9,detail)
	# Hot-path colors must exactly equal the scalar reference, including
	# the finish seam and reaction horizon crossing onto the next lap.
	var from:=nav.length_m-10.0
	var progress:=PackedFloat64Array()
	for d in range(0,51):progress.append(from+float(d)*.7)
	var batch:=guide.urgencies(progress,from,target,1.0)
	var discrepancy:=0.0
	for i in progress.size():discrepancy=maxf(discrepancy,absf(float(batch[i])-guide.urgency(progress[i],from,target,1.0)))
	check("ordered_gradient_matches_scalar_through_lap_wrap",batch.size()==progress.size() and discrepancy<.00001,discrepancy)
	var seam:=nav.station_near(nav.point_at(1.0),nav.length_m-1.0,2.0)
	check("projection_preserves_actual_lap_wrap",seam<2.0,seam)
	car.queue_free();world.queue_free();await process_frame
func brake_trace(id:String,wet:float)->void:
	var setup:=setup_car(id,wet)
	var world:Node=setup.world;var car:VehicleController2D=setup.car
	Grid.teleport(car,Grid.pose(Vector2(100,100),Vector2.RIGHT))
	car.linear_velocity=Vector2.RIGHT*35.0
	var start:=car.global_position/20.0
	var cap:=0.0;var stopped:=false
	for i in 1200:
		await physics_frame
		car.step_vehicle(1.0/120.0,Vector4(0,1,0,0))
		if i==10:cap=Advice.brake_cap(car.config,car.effective_mass_kg(),car.mission_payload_mass_kg(),car.surface_grip)
		if car.linear_velocity.length()<1.0:stopped=true;break
	var distance:=start.distance_to(car.global_position/20.0)
	var measured:float=(35.0*35.0-1.0)/maxf(1.0,2.0*distance)
	check("advisory_braking_reserves_real_measured_physical_margin",stopped and cap<=measured*1.05 and cap>measured*.6,{"model":id,"rain":wet,"advisory_decel":cap,"actual_decel":measured,"distance_m":distance})
	car.queue_free();world.queue_free();await process_frame
func geometry_and_lead()->void:
	var setup:=setup_car("acura-tlx",0.0)
	var world:Node=setup.world;var car:VehicleController2D=setup.car
	var nav:=Navigation.new()
	nav.setup(PackedVector2Array([Vector2(0,0),Vector2(200,0),Vector2(240,0),Vector2(240,40),Vector2(240,150)]),false)
	nav.set_ground_surface_provider(world);nav.update_envelope(car)
	var guide:=Advice.new();guide.reset(nav);guide.update(car)
	check("distant_corner_not_red_before_braking_is_required",guide.urgency(240,30,40,1.0)<.1)
	check("too_fast_actual_corner_approach_remains_red",guide.urgency(210,210,45,1.0)>1.9)
	var straight:=Navigation.new();straight.setup(PackedVector2Array([Vector2(0,0),Vector2(1000,0)]),false)
	straight.set_ground_surface_provider(world);straight.update_envelope(car)
	guide.reset(straight);guide.update(car)
	check("no_blanket_red_on_truly_straight_fast_route",guide.urgency(400,400,120,1.0)<.01)
	var crossing:=Navigation.new()
	crossing.setup(PackedVector2Array([Vector2(-100,-100),Vector2(100,100),Vector2(-100,100),Vector2(100,-100),Vector2(-100,-100)]),true)
	var first:=sqrt(20000.0)
	var second:=first*3.0+200.0
	var p1:=crossing.station_near(Vector2.ZERO,first-1.0,1.0)
	var p2:=crossing.station_near(Vector2.ZERO,second-1.0,1.0)
	check("projection_keeps_each_overlapping_branch_separate",absf(p1-first)<.01 and absf(p2-second)<.01,[p1,p2])
	var moved:=Vector2(70,-70)
	var displaced:=crossing.station_near(moved,first,0.0)
	check("displaced_car_recovers_actual_nearest_route",absf(displaced-crossing.station_at(moved))<.01,displaced)
	car.queue_free();world.queue_free();await process_frame
func run()->void:
	await geometry_and_lead()
	for id in ["acura-tlx","audi-r8"]:
		for wet in [0.0,1.0]:
			await drive(id,wet,29.0 if wet==0.0 else 25.0,true)
			await drive(id,wet,36.0 if wet==0.0 else 29.0,false)
			await brake_trace(id,wet)
	print("PLAYER RACE ADVISORY: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
