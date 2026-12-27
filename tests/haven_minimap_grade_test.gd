extends SceneTree
## Actual authored Blackline tunnel, same-XY grade reconciliation, cached render-only chunks.
const Elevation=preload("res://scripts/world/road_elevation.gd")
func _initialize()->void:call_deferred("run")
func run()->void:
	set_meta("streetbound_test_native_minimap",true)
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):quit(2);return
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var mini:Control=hud.mini_view
	car.global_position=Vector2(2350,720)*20.0
	car.reset_physics_interpolation()
	if not car.reconcile_road_contact(-1,0.0):quit(3);return
	for i in 60:await process_frame
	var mirror:Node2D=mini.ink.mirror
	var nodes:Array[Node2D]=[]
	for chunk in mirror.chunks.values():
		for node in chunk.tunnel_art:
			if int(node.get_meta("road_layer"))==-1:nodes.append(node)
	var built:int=mirror.built_count
	var revision:int=mirror.grade_revision
	var initial_hidden:=nodes.size()>0 and nodes.all(func(node):return not node.visible)
	print("SURFACE HIDDEN ",initial_hidden," nodes ",nodes.size()," layer ",game.ground.viewed_road_layer," built ",built)
	if not initial_hidden:quit(4);return
	# Same XY actual authored road contact; no new chunk request needed.
	if not car.reconcile_road_contact(46,-Elevation.HEIGHT_M):quit(5);return
	for i in 5:await process_frame
	var underground:=nodes.all(func(node):return node.visible)
	print("UNDERGROUND SHOWN ",underground," layer ",game.ground.viewed_road_layer," revision ",mirror.grade_revision," built ",mirror.built_count)
	if not underground or mirror.built_count!=built or mirror.grade_revision<=revision:quit(6);return
	if not car.reconcile_road_contact(-1,0.0):quit(7);return
	for i in 5:await process_frame
	var restored:=nodes.all(func(node):return not node.visible)
	print("SURFACE RESTORED ",restored," layer ",game.ground.viewed_road_layer," built ",mirror.built_count)
	print("HAVEN MINIMAP GRADE: ", "PASS" if restored and mirror.built_count==built else "FAIL")
	quit(0 if restored and mirror.built_count==built else 1)
