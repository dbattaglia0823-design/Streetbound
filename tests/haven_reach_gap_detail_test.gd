extends "res://tests/haven_reach_attached_rows_test.gd"
## Real native guardrail placement and vehicle contact in the published map.
## Run only in a disposable QA profile with the Haven descriptor selected.
const Guardrails=preload("res://scripts/world/guardrail_geometry.gd")

func guardrail_spans(prop:Dictionary)->Array:
	var path:PackedVector2Array=Guardrails.runtime_path_m(prop)
	var spans:Array=[]
	for i in range(1,path.size()):
		var a:Vector2=path[i-1];var b:Vector2=path[i]
		var count:=maxi(1,ceili(a.distance_to(b)/Guardrails.MAX_COLLISION_SPAN_M))
		for j in count:
			var x:=a.lerp(b,float(j)/count);var y:=a.lerp(b,float(j+1)/count)
			spans.append({"a":x,"b":y,"center":(x+y)*.5})
	return spans

func actual_span(world:Node,car:VehicleController2D,prop:Dictionary,span:Dictionary)->bool:
	var at:Vector2=span.center
	var cell:=Vector2i(floori(at.x/world.chunk_m),floori(at.y/world.chunk_m))
	car.global_position=at*PPM;car.reset_physics_interpolation()
	world.stream_at(at*PPM)
	if not world.chunks.has(cell):world._build_chunk(cell)
	await frames(4)
	var chunk:Node=world.chunks.get(cell)
	if not is_instance_valid(chunk) or not chunk.stream_active or not chunk.setup_complete:return false
	var render_ids:Dictionary={};render_assignment(chunk,render_ids)
	if not render_ids.has(Scenery.editor_key(prop)):return false
	var body:StaticBody2D=chunk.collider_body
	if not is_instance_valid(body):return false
	var query:=PhysicsPointQueryParameters2D.new()
	query.position=at*PPM;query.exclude=[car.get_rid()];query.collision_mask=1
	var axis:Vector2=(Vector2(span.b)-Vector2(span.a)).normalized()
	var rail_scale:Array=prop.get("guardrail_scale",[1.0,1.0])
	var width:float=float(prop.get("guardrail_width",.65))*maxf(float(rail_scale[0]),float(rail_scale[1]))
	for hit in world.get_world_2d().direct_space_state.intersect_point(query,32):
		if hit.collider!=body or hit_key(hit)!="authored:"+str(prop.authoring_id):continue
		var shape:CollisionShape2D=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
		if not shape.shape is RectangleShape2D or shape.disabled:continue
		if shape.global_position.distance_to(at*PPM)>.05*PPM:continue
		var size:Vector2=shape.shape.size/PPM
		var expected_span:float=Vector2(span.a).distance_to(span.b)+.04
		if absf(size.x-expected_span)>.02 or absf(size.y-width)>.02 or absf(Vector2.RIGHT.rotated(shape.global_rotation).dot(axis))<.999:continue
		return true
	return false

func actual_rail_contact(world:Node,car:VehicleController2D,prop:Dictionary,span:Dictionary,side:float,distance:float)->Dictionary:
	var center:Vector2=span.center;var tangent:Vector2=(Vector2(span.b)-Vector2(span.a)).normalized()
	var normal:=tangent.orthogonal()*side;var start:=center+normal*distance
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(start,-normal));world.stream_at(car.global_position);await frames(12)
	var ray:=contact_for(world,car,start,center-normal*1.5)
	var expected:="authored:"+str(prop.authoring_id)
	if hit_key(ray)!=expected:return {"eligible":false,"first":hit_key(ray)}
	var body_shape:CollisionShape2D=car.get_node("CollisionShape2D")
	var overlap:=PhysicsShapeQueryParameters2D.new();overlap.shape=body_shape.shape;overlap.transform=body_shape.global_transform
	overlap.collision_mask=1;overlap.exclude=[car.get_rid()]
	if not world.get_world_2d().direct_space_state.intersect_shape(overlap,16).is_empty():return {"eligible":false,"reason":"starting capsule obstructed"}
	var contacts:Array=[];var cb:=func(speed:float,p:Vector2,_n:Vector2,_vel:Vector2):contacts.append([speed,p/PPM])
	car.crash_contact.connect(cb);car.external_input=true;car.command=Vector4.ZERO;car.set_physics_process(true)
	var furthest:=0.0;var first_tick:=-1;var peak_speed:=0.0
	for tick in 1440:
		var speed:=car.linear_velocity.length()
		peak_speed=maxf(peak_speed,speed)
		car.command=Vector4(.30 if speed<2.0 else (.14 if speed<3.4 else 0.0),.25 if speed>3.4 else 0.0,0.0,0.0)
		await physics_frame
		var progress:float=(start-car.global_position/PPM).dot(normal)
		furthest=maxf(furthest,progress)
		if first_tick<0 and not contacts.is_empty():first_tick=tick
		if first_tick>=0 and tick-first_tick>=45:break
		if progress>distance+1.0:break
	car.command=Vector4.ZERO;car.set_physics_process(false);car.crash_contact.disconnect(cb)
	var intended:=false;var impact_owner:=""
	if not contacts.is_empty():
		var first:Vector2=contacts[0][1]
		impact_owner=hit_key(contact_for(world,car,first+normal*.8,first-normal*.8))
		intended=impact_owner==expected and absf((first-center).dot(normal))<1.5 and absf((first-center).dot(tangent))<2.0
	return {"eligible":true,"blocked":first_tick>=0 and intended and furthest>=.8 and furthest<distance,
		"rail":str(prop.authoring_id),"impact_owner":impact_owner,"first_contact":contacts[0] if not contacts.is_empty() else [],"contacts":contacts.size(),
		"start":start,"end":car.global_position/PPM,"moved_m":furthest,"peak_speed_mps":peak_speed}

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):printerr("FAIL isolated profile");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var active:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Pub.MANIFEST))
	if descriptor!=active or Pub.current().id!="haven-reach.world.json":printerr("FAIL exact published Haven required");quit(1);return
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle;car.set_physics_process(false);game.vehicle_ownership.persist_enabled=false
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	var rails:Array=world.data.props.filter(func(prop):return str(prop.kind)=="guardrail")
	check("actual_native_guardrails_present",rails.size()>0,rails.size())
	check("all_nine_authored_city_gap_rails_retained",rails.filter(func(p):return str(p.get("authoring_id","")).begins_with("prop-city-gap-rail-")).size()==9)
	var verified:=0;var expected:=0;var misses:Array=[]
	for rail in rails:
		var spans:=guardrail_spans(rail)
		expected+=spans.size()
		for span in spans:
			if await actual_span(world,car,rail,span):verified+=1
			else:misses.append([rail.authoring_id,span.center])
	check("all_native_guardrail_spans_have_registered_exact_collision",expected>0 and verified==expected and misses.is_empty(),{"rails":rails.size(),"expected_spans":expected,"registered":verified,"misses":misses})
	var used:Array=[]
	for vehicle_id in ["acura-integra","ford-f150"]:
		if not check("actual_vehicle_loaded_"+vehicle_id,Catalog.select(car,Catalog.find_by_id(vehicle_id))):continue
		var result:Dictionary={}
		for rail in rails:
			if rail.authoring_id in used:continue
			for span in guardrail_spans(rail):
				if Vector2(span.a).distance_to(span.b)<1.5:continue
				for distance in [7.0,5.5]:
					for side in [1.0,-1.0]:
						var attempt:Dictionary=await actual_rail_contact(world,car,rail,span,side,distance)
						if bool(attempt.get("eligible",false)):
							result=attempt
							break
					if bool(result.get("eligible",false)):break
				if bool(result.get("eligible",false)):break
			if bool(result.get("eligible",false)):break
		if not result.is_empty():used.append(result.rail)
		check("real_"+vehicle_id+"_cannot_cross_guardrail",bool(result.get("blocked",false)),result)
	check("active_map_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	print("HAVEN GAP DETAIL: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(1 if failures>0 else 0)
