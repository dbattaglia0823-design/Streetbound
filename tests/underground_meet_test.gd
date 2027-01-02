extends SceneTree
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const ContactVisual=preload("res://scripts/world/contract_contact_visual.gd")
const Batch=preload("res://scripts/world/environment_light_batch.gd")
const Waterfall=preload("res://scripts/world/waterfall_flow_batch.gd")
var failures:Array[String]=[]

func _initialize()->void:call_deferred("run")
func check(name:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,detail])
	if not ok:failures.append(name)

func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:quit(1);return
	var archive:=FileAccess.get_file_as_string(args[0])
	var qa_file:="user://streetbound-maps/qa-underground-meet-%d.json"%OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(qa_file.get_base_dir()))
	var file:=FileAccess.open(qa_file,FileAccess.WRITE)
	file.store_string(archive);file.close()
	set_meta("streetbound_test_drive_archive",qa_file)
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 12:await process_frame
	var world:Node=main.ground
	var car:VehicleController2D=main.vehicle
	car.set_physics_process(false)
	check("production_baked_stacked_fixture_reloads",world.initialization_complete and world.loaded_archive_path==qa_file and world.data.roads.size()==2 and world.data.props.size()==11)
	if not world.initialization_complete:quit(1);return
	var markers:Node=main.authored_map_markers
	var contracts:Node=main.driving_contracts
	check("real_contract_services_exist",is_instance_valid(markers) and is_instance_valid(contracts))
	check("real_contact_texture_has_alpha_and_expected_dimensions",ContactVisual.PERSON_TEXTURE.get_size()==Vector2(256,227) and ContactVisual.PERSON_TEXTURE.get_image().detect_alpha()!=Image.ALPHA_NONE)
	check("realistic_contact_world_scale",is_equal_approx(ContactVisual.PERSON_SIZE.x/20.0,0.65) and ContactVisual.PERSON_SIZE.y/20.0<.7)
	car.global_position=Vector2(120,200)*20.0
	car.rotation=PI*.5
	car.linear_velocity=Vector2.ZERO
	world.stream_at(car.global_position)
	while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
	await physics_frame
	var contact_rows:Dictionary={}
	for marker in markers.markers:
		if marker.type=="contract_contact":contact_rows[Objective.marker_layer(marker)]=marker
	check("distinct_graded_contacts_reloaded",contact_rows.size()==2 and contact_rows[0].x==contact_rows[-1].x and contact_rows[0].y==contact_rows[-1].y)
	var cell:=Vector2i((Vector2(120,210)/float(world.chunk_m)).floor())
	var chunk:Node=world.chunks[cell]
	check("waterfall_asset_reloaded_on_both_grades_without_collision",world.data.props.filter(func(prop:Dictionary)->bool:return Waterfall.matches(prop) and not bool(prop.solid)).size()==2)
	check("same_waterfall_texture_available_in_runtime",preload("res://scripts/world/coast_art.gd").project_sprite(Waterfall.PATH)!=null)
	check("one_shared_flow_canvas_per_authored_grade",chunk.waterfall_flows.size()==2 and chunk.waterfall_flows[0].material==chunk.waterfall_flows[1].material and chunk.waterfall_flows[0].material.shader==Waterfall.Flow)
	var meetup_props:Array=world.data.props.filter(func(prop:Dictionary)->bool:return str(prop.get("asset_path","")).contains("/Underground Meetup/"))
	check("all_seven_meet_props_reloaded_on_underground_grade",meetup_props.size()==7 and meetup_props.all(func(prop:Dictionary)->bool:return int(prop.get("road_layer",0))==-1 and preload("res://scripts/world/coast_art.gd").project_sprite(str(prop.asset_path))!=null))
	for layer in [0,-1,0]:
		var grade_ok:=car.reconcile_road_contact(-1,0.0) if layer==0 else car.reconcile_road_contact(1,-6.0)
		check("grade_contact_%d"%layer,grade_ok and car.road_layer==layer)
		world.viewed_road_layer=layer
		chunk.update_grade_visibility(layer,0)
		chunk.set_environment_night(.8,0.7 if layer==0 else 0.0)
		await process_frame
		var nearby:Array=markers.nearby_markers()
		check("only_matching_level_contact_%d"%layer,nearby.size()==1 and int(Objective.marker_layer(nearby[0]))==layer,nearby)
		var contact:Dictionary=contact_rows[layer]
		var offer:Dictionary=contact.properties.offers[0]
		check("matching_offer_available_%d"%layer,contracts.offer_start_reason(contact,offer).is_empty(),contracts.offer_start_reason(contact,offer))
		var wrong:Dictionary=contact_rows[-1 if layer==0 else 0]
		check("wrong_grade_offer_rejected_%d"%layer,not contracts.offer_start_reason(wrong,wrong.properties.offers[0]).is_empty())
		markers._process(.2)
		check("actual_prompt_%d"%layer,markers.prompt.visible and markers.prompt.text.contains("TALK TO CONTACT"),markers.prompt.text)
		markers.activate()
		var screen:Node=markers.contact_screen
		check("actual_matching_offer_board_%d"%layer,screen.is_open and screen.active_contact.id==contact.id and screen.offers.size()==1 and screen.offers[0].title==offer.title)
		screen.close_screen()
		var visible_contacts:Array=[]
		for child in markers.get_children():
			if child.get_script()==ContactVisual:
				child._process(0)
				if child.visible:visible_contacts.append(child.road_layer)
		check("contact_visual_grade_isolated_%d"%layer,visible_contacts==[layer],visible_contacts)
		var visible_person:Node2D
		for child in markers.get_children():
			if child.get_script()==ContactVisual and child.visible:visible_person=child
		check("person_is_visual_only_%d"%layer,is_instance_valid(visible_person) and visible_person.get_child_count()==0)
		check("correct_person_z_%d"%layer,is_instance_valid(visible_person) and not visible_person.z_as_relative and visible_person.z_index==(51 if layer<0 else 11))
		# Optional actual GPU fixture captures, at standard zoom and detail
		# zoom. Never change or save the author's map or car position.
		var proof_dir:=OS.get_environment("STREETBOUND_CONTACT_PROOF_DIR")
		if not proof_dir.is_empty() and DisplayServer.get_name()!="headless" and is_instance_valid(visible_person):
			var camera:=root.get_camera_2d()
			if is_instance_valid(camera):
				var old_position:=camera.global_position
				var old_zoom:=camera.zoom
				var was_processing:=camera.is_processing()
				var was_physics_processing:=camera.is_physics_processing()
				var previous_car:=car.global_position
				car.global_position=visible_person.global_position+Vector2(0.0,100.0)
				camera.set_process(false);camera.set_physics_process(false)
				camera.global_position=visible_person.global_position
				for zoom in [.62,4.0]:
					camera.zoom=Vector2.ONE*zoom
					camera.force_update_scroll()
					await process_frame
					await RenderingServer.frame_post_draw
					var captured:=root.get_texture().get_image()
					var file_name:="%s/contact-grade-%d-zoom-%d.png"%[proof_dir,layer,roundi(zoom*100)]
					check("contact_gpu_capture_%d_%d"%[layer,roundi(zoom*100)],captured.save_png(file_name)==OK,file_name)
				camera.global_position=old_position;camera.zoom=old_zoom
				camera.set_process(was_processing);camera.set_physics_process(was_physics_processing)
				car.global_position=previous_car
		var lit:Array=[]
		for child in chunk.get_children():
			if child.get_script()!=Batch or not child.visible:continue
			var source_layer:int=int(child.get_meta("road_layer",0))
			for source in child.sources:
				if Vector2(source.p).distance_to((Vector2(120,210)-chunk.origin_m)*20.0)<.1:lit.append(source_layer)
		check("lamp_visible_only_on_correct_level_%d"%layer,lit==[layer],lit)
		var moving_flows:Array=chunk.waterfall_flows.filter(func(flow:Node2D)->bool:return flow.visible)
		check("waterfall_flow_grade_and_rotation_%d"%layer,moving_flows.size()==1 and moving_flows[0].road_layer==layer and is_equal_approx(float(moving_flows[0].prop_list[0].angle),PI*.5 if layer==0 else PI) and not moving_flows[0].is_processing(),moving_flows.size())
		if layer<0 and not moving_flows.is_empty():check("underground_waterfall_flow_above_pavement",not moving_flows[0].z_as_relative and moving_flows[0].z_index>Elevation.UNDERGROUND_ROAD_Z+3)
	# Test real render order and time/weather isolation on the reused batch.
	var ground:Node=chunk.environment_lights
	var underground:Node=chunk.graded_environment_lights[-1]
	check("lamp_glow_above_actual_tunnel_pavement_and_below_car",underground.z_index>Elevation.UNDERGROUND_ROAD_Z+4 and underground.z_index<Elevation.SURFACE_VEHICLE_Z+Elevation.UNDERGROUND_VEHICLE_OFFSET)
	check("surface_wet_reflection_prepared",ground.reflection_prepared and ground.reflection_sources.size()>0 and ground.reflection_canvas.visible)
	car.reconcile_road_contact(1,-6.0);world.viewed_road_layer=-1
	chunk.update_grade_visibility(-1,0);chunk.set_environment_night(0.0,0.9)
	check("underground_lamp_stays_lit_in_day_and_dry",underground.visible and not ground.visible and underground.self_modulate.a>.5 and not underground.reflection_canvas.visible)
	# If an elevated wet surface is queried, its support comes from that
	# grade, never the co-located ground road. No artificial tunnel rain.
	underground._prepare_reflections()
	check("grade_reflection_samples_real_support",underground.reflection_sources.size()==2)
	chunk.set_stream_active(false)
	check("dormant_chunk_extinguishes_grade_lights",not underground.visible and not ground.visible)
	check("dormant_chunk_suspends_all_waterfall_canvases",chunk.waterfall_flows.all(func(flow:Node2D)->bool:return not flow.visible))
	chunk.set_stream_active(true);chunk.set_environment_night(.8,0.0)
	check("reactivated_grade_lamp_uses_existing_cached_sources",underground.visible and underground.sources.size()==2 and underground.sources.any(func(source:Dictionary)->bool:return source.color==Color("#65dcff")))
	car.reconcile_road_contact(-1,0.0);world.viewed_road_layer=0
	chunk.update_grade_visibility(0,0);chunk.set_environment_night(0.0,0.0)
	check("daytime_surface_does_not_retain_underground_glow",not ground.visible and not underground.visible)
	main.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(qa_file))
	remove_meta("streetbound_test_drive_archive")
	print("UNDERGROUND MEET: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
