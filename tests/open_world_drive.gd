extends SceneTree
## A conservative test driver uses the actual controller across the active
## immutable original Testing Map: loop arterial, east connector, return curve.
## The current active map is tested separately by open_world_test.gd.
var world: MorrowCoast
var car: VehicleController2D
var route := PackedVector2Array()

func _initialize() -> void:
	call_deferred("run")

func vec(raw: Array) -> Vector2:
	return Vector2(float(raw[0]),float(raw[1]))

func run() -> void:
	var fixture_path:=preload("res://scripts/world/world_publication.gd").DEFAULT_ARCHIVE
	set_meta("streetbound_test_drive_archive",fixture_path)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 8:await process_frame
	world = main.ground
	car = main.vehicle
	if world.loaded_archive_path!=fixture_path:
		printerr("FAIL Historical Testing Map fixture not loaded")
		quit(1);return
	# These legacy deterministic world-drive scripts test ROAD geometry.
	# With new real traffic collision they otherwise hit a random moving car
	# instead of testing the authored drivable route. Traffic collisions and
	# route recovery have their own dedicated regression suite.
	var traffic: Node2D = world.get_node_or_null("AmbientTraffic")
	if traffic != null:
		traffic.set("enabled",false)
		traffic.call("clear_traffic")
	car.set_physics_process(false)
	# Current authored route: follow the southern loop east, pass the real
	# linked junction into the long east connector, then turn north/west onto
	# the return route. Use immutable baked geometry rather than retired IDs.
	var paths:Dictionary={}
	for road in world.data.roads:
		if int(road.id) in [0,20,21]:paths[int(road.id)]=road.points
	var linked_a:=false
	var linked_b:=false
	for link in world.data.road_connections:
		var a:=int(link[0])
		var b:=int(link[1])
		if mini(a,b)==0 and maxi(a,b)==20:linked_a=true
		if mini(a,b)==20 and maxi(a,b)==21:linked_b=true
	if paths.size()!=3 or not linked_a or not linked_b:
		printerr("FAIL Testing Map connected route absent")
		quit(1)
		return
	var first:int=0
	var gap:=INF
	for i in paths[0].size():
		var d:=vec(paths[0][i]).distance_to(vec(paths[20][0]))
		if d<gap:gap=d;first=i
	var second:int=0
	var end_gap:=INF
	for i in paths[21].size():
		var d:=vec(paths[21][i]).distance_to(vec(paths[20][-1]))
		if d<end_gap:end_gap=d;second=i
	if first<30 or second+80>=paths[21].size() or gap>3.0 or end_gap>3.0:
		printerr("FAIL Authored route does not meet at junctions: ",[first,second,gap,end_gap])
		quit(1)
		return
	for i in range(first+1):route.append(vec(paths[0][i]))
	for raw in paths[20]:
		var p:=vec(raw)
		if route[-1].distance_to(p)>.001:route.append(p)
	for i in range(second,second+81):
		var p:=vec(paths[21][i])
		if route[-1].distance_to(p)>.001:route.append(p)
	var route_length:=0.0
	for i in range(1,route.size()):route_length+=route[i-1].distance_to(route[i])
	if route.size()<100 or route_length<1000.0:
		printerr("FAIL Empty or trivially short world drive route")
		quit(1)
		return
	print("WORLD DRIVE ROUTE: ",route_length," m, 3 connected roads")
	car.position=route[0]*20
	car.rotation=(route[1]-route[0]).angle()+PI/2
	car.linear_velocity=Vector2.ZERO
	world.stream_at(car.position)
	while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
	car.reset_physics_interpolation()
	await physics_frame
	var progress := 0
	var grass_frames := 0
	var asphalt_frames:=0
	var travelled:=0.0
	var prior_position:=car.position/20.0
	var impacts := [0]
	car.impacted.connect(func(strength: float):
		if strength>1.0:
			impacts[0]+=1
			print("DRIVE IMPACT: position=",car.position/20," strength=",strength))
	var finished := false
	var ticks := 0
	for frame in 30000:
		await physics_frame
		ticks = frame+1
		var p := car.position/20
		travelled+=p.distance_to(prior_position)
		prior_position=p
		var closest := INF
		for i in range(maxi(0,progress-2),mini(route.size(),progress+24)):
			var d := p.distance_squared_to(route[i])
			if d<closest:
				closest=d
				progress=i
		var speed := car.linear_velocity.length()
		var target_index := progress
		var reach := 0.0
		while target_index<route.size()-1 and reach<maxf(7.0,speed*.7):
			reach+=route[target_index].distance_to(route[target_index+1])
			target_index+=1
		var to_target := route[target_index]-p
		var forward := Vector2.UP.rotated(car.rotation)
		var error := forward.angle_to(to_target)
		var turn := absf(error)
		var desired_speed := 16.0 if turn<.15 else (10.0 if turn<.45 else 5.0)
		# Brake before a sharp junction turn, rather than beginning a fast turn
		# from the driveway and cutting through the off-road corner buildings.
		var preview := progress
		var ahead := 0.0
		var upcoming_turn := 0.0
		while preview<route.size()-2 and ahead<maxf(16,speed*1.4):
			var segment := route[preview+1]-route[preview]
			if segment.length()>.05: upcoming_turn=maxf(upcoming_turn,absf(forward.angle_to(segment)))
			ahead+=segment.length()
			preview+=1
		if upcoming_turn>.9: desired_speed=minf(desired_speed,4.5)
		elif upcoming_turn>.45: desired_speed=minf(desired_speed,7.0)
		var steer := clampf(error*3.0+car.slip_angle*.4-car.yaw_rate*.12,-1,1)
		var throttle := clampf((desired_speed-speed)*.5,0,1)
		var brake := clampf((speed-desired_speed)*.3,0,.75)
		car.step_vehicle(1.0/120,Vector4(throttle,brake,steer,0))
		if car.surface=="GRASS": grass_frames+=1
		if car.surface=="ASPHALT":asphalt_frames+=1
		if progress>=route.size()-3 and p.distance_to(route[-1])<6:
			finished=true
			break
	print("WORLD DRIVE: arrived=%s time=%.1fs impacts=%d grass=%.2f%% progress=%d/%d" % [finished,ticks/120.0,impacts[0],100.0*grass_frames/maxi(1,ticks),progress,route.size()])
	print("PHYSICAL DISTANCE: %.2f / route %.2f m ; asphalt %.2f%%"%[travelled,route_length,100.0*asphalt_frames/maxi(1,ticks)])
	var passed:bool=finished and impacts[0]==0 and float(grass_frames)/ticks<.05 and float(asphalt_frames)/ticks>.95 and travelled>=route_length*.90
	main.queue_free()
	await process_frame
	await process_frame
	quit(0 if passed else 1)
