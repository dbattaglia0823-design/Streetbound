extends SceneTree
## Actual-controller drive through three linked mountain hairpins in a baked
## independent Test Drive fixture. Does not depend on retired geography.
const Library=preload("res://scripts/dev/native_map_library.gd")
var world: MorrowCoast
var car: VehicleController2D
var route := PackedVector2Array()

func _initialize() -> void:
	call_deferred("run")

func vec(raw: Array) -> Vector2:
	return Vector2(float(raw[0]),float(raw[1]))

func fixture_road(id:int, points:PackedVector2Array)->Dictionary:
	var raw:Array=[]
	for p in points:raw.append({"x":p.x,"y":p.y})
	return {"id":"road-%d"%id,"name":"Switchback %d"%id,"roadClass":"mountain","surface":"asphalt","width":12.0,"lanes":2,"points":raw,"autoGuardrails":{"left":[10,90]}}
func fixture_archive()->String:
	var folder:="user://streetbound-maps/switchback-test-%d"%Time.get_ticks_usec()
	OS.set_environment("STREETBOUND_MAP_LIBRARY",folder)
	var doc:=Library.create("Linked Switchback Fixture",800,650,"grass")
	# Three independently authored roads share exact tangent endpoints. Each
	# has a 180 degree radius-24 m bend, and no crossed pavement or shortcuts.
	var roads:Array=[]
	var y:=180.0
	for i in 3:
		var centre_x:=300.0 if i%2==0 else 160.0
		var start_x:=230.0
		var points:=PackedVector2Array([Vector2(start_x,y),Vector2(centre_x,y)])
		for k in range(1,13):
			var angle:=lerpf(-PI/2.0,PI/2.0,float(k)/12.0) if i%2==0 else lerpf(-PI/2.0,-PI*1.5,float(k)/12.0)
			points.append(Vector2(centre_x,y+24)+Vector2.RIGHT.rotated(angle)*24)
		points.append(Vector2(start_x,y+48))
		roads.append(fixture_road(i,points))
		y+=48.0
	doc.roads=roads
	doc.markers=[{"id":"marker-0","type":"player_spawn","name":"Switchback Start","x":230,"y":180,"rotation":90.0}]
	var file:=Library.save(doc,"switchbacks.world.json")
	if file.is_empty():return ""
	var source:=Library.folder().path_join(file)
	var archive:=Library.folder().path_join(file+".test-drive.stream.json")
	var output:Array=[]
	var code:=OS.execute("python3",PackedStringArray([ProjectSettings.globalize_path("res://tools/build_custom_test_world.py"),"--source",ProjectSettings.globalize_path(source),"--output",ProjectSettings.globalize_path(archive)]),output,true)
	if code!=0 or not FileAccess.file_exists(archive):
		printerr("FAIL Switchback fixture bake: ",output)
		return ""
	set_meta("streetbound_test_drive_archive",archive)
	set_meta("streetbound_test_drive_map",file)
	return archive
func run() -> void:
	if fixture_archive().is_empty():
		quit(1)
		return
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 16:await process_frame
	world = main.ground
	car = main.vehicle
	# These legacy deterministic world-drive scripts test ROAD geometry.
	# With new real traffic collision they otherwise hit a random moving car
	# instead of testing the authored drivable route. Traffic collisions and
	# route recovery have their own dedicated regression suite.
	var traffic: Node2D = world.get_node_or_null("AmbientTraffic")
	if traffic != null:
		traffic.set("enabled",false)
		traffic.call("clear_traffic")
	car.set_physics_process(false)
	# Use exactly the baked centreline of each linked authored road, with
	# explicit contiguity and minimum travel length checks before indexing.
	var segment_count:=0
	var prior_node:=""
	for id in 3:
		var found:Dictionary={}
		for road in world.data.roads:
			if str(road.name)=="Switchback %d"%id:
				found=road
				break
		if found.is_empty() or found.points.size()<8 or (id>0 and str(found.start)!=prior_node):
			printerr("FAIL Switchback road absent or disconnected: ",id)
			quit(1)
			return
		prior_node=str(found.end)
		for raw in found.points:
			var p:=vec(raw)
			if route.is_empty() or route[-1].distance_to(p)>.001:route.append(p)
		segment_count+=1
	var route_length:=0.0
	for i in range(1,route.size()):route_length+=route[i-1].distance_to(route[i])
	if segment_count!=3 or route.size()<30 or route_length<350.0 or not bool(main.custom_test_drive):
		printerr("FAIL Invalid linked switchback route: ",[segment_count,route.size(),route_length])
		quit(1)
		return
	print("SWITCHBACK ROUTE: ",segment_count," linked roads, ",route_length," m")
	car.position=route[0]*20
	car.rotation=(route[1]-route[0]).angle()+PI/2
	car.linear_velocity=Vector2.ZERO
	world.stream_at(car.position)
	while not world.pending.is_empty(): world._build_chunk(world.pending.pop_front())
	car.reset_physics_interpolation()
	await physics_frame
	var progress := 0
	var grass_frames := 0
	var asphalt_frames:=0
	var travelled:=0.0
	var prior_position:=car.position/20.0
	var impacts := [0]
	car.impacted.connect(func(strength: float):
		if strength>1.0: impacts[0]+=1)
	var finished := false
	var ticks := 0
	for frame in 24000:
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
		while target_index<route.size()-1 and reach<maxf(5.0,speed*.65):
			reach+=route[target_index].distance_to(route[target_index+1])
			target_index+=1
		var to_target := route[target_index]-p
		var forward := Vector2.UP.rotated(car.rotation)
		var error := forward.angle_to(to_target)
		var turn := absf(error)
		var desired_speed := 9.0 if turn<.15 else (6.5 if turn<.45 else 4.5)
		var steer := clampf(error*3.0+car.slip_angle*.4-car.yaw_rate*.12,-1,1)
		var throttle := clampf((desired_speed-speed)*.5,0,1)
		var brake := clampf((speed-desired_speed)*.3,0,.75)
		car.step_vehicle(1.0/120,Vector4(throttle,brake,steer,0))
		if car.surface=="GRASS": grass_frames+=1
		if car.surface=="ASPHALT":asphalt_frames+=1
		if progress>=route.size()-3 and p.distance_to(route[-1])<6:
			finished=true
			break
	print("MOUNTAIN DRIVE: arrived=%s time=%.1fs impacts=%d grass=%.2f%% progress=%d/%d" % [finished,ticks/120.0,impacts[0],100.0*grass_frames/maxi(1,ticks),progress,route.size()])
	print("PHYSICAL DISTANCE: %.2f / route %.2f m ; asphalt %.2f%%"%[travelled,route_length,100.0*asphalt_frames/maxi(1,ticks)])
	var passed:bool=finished and impacts[0]==0 and float(grass_frames)/ticks<.05 and float(asphalt_frames)/ticks>.95 and travelled>=route_length*.90
	main.queue_free()
	await process_frame
	await process_frame
	quit(0 if passed else 1)
