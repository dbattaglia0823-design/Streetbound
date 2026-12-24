extends SceneTree
## Real garage and robbery contract UI, not a mocked roster. Capture optional.
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Portraits=preload("res://scripts/ui/crew_portraits.gd")
var failures:=0
var capture_dir:=""
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail]);if not ok:failures+=1
func settle(frames:int=8)->void:
	for i in frames:await process_frame
func capture(label:String)->void:
	if capture_dir.is_empty():return
	await RenderingServer.frame_post_draw
	check("capture_"+label,root.get_texture().get_image().save_png(capture_dir.path_join(label+".png"))==OK)
func contained(control:Control,parent:Control)->bool:
	return parent.get_global_rect().grow(.5).encloses(control.get_global_rect())
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	capture_dir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	var candidate:=Pub.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await settle(30)
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var economy:VehicleOwnership=game.vehicle_ownership
	economy.persist_enabled=false
	var menu=game.pause_menu
	var dash=menu.dashboard
	var garage:Dictionary={}
	var contact:Dictionary={};var offer_index:=-1
	for marker in game.authored_map_markers.markers:
		if str(marker.id)=="marker-home":garage=marker
		if str(marker.type)!="contract_contact":continue
		var offers:Array=marker.get("properties",{}).get("offers",[])
		for i in offers.size():
			if Rules.robbery_payload(offers[i]).x==3 and not Rules.robbery_profile(offers[i]).is_empty():
				contact=marker;offer_index=i;break
		if not garage.is_empty() and not contact.is_empty():break
	check("real_authored_home_and_three_seat_robbery",not garage.is_empty() and not contact.is_empty() and offer_index>=0)
	car.global_position=Vector2(garage.x,garage.y)*20
	car.linear_velocity=Vector2.ZERO
	menu.open_garage();await settle()
	check("actual_garage_open",menu.menu_state=="garage" and paused)
	dash.content.get_node("GarageCrew").pressed.emit();await settle()
	check("actual_crew_page_open",dash.section=="crew")
	var regions:Array[Rect2]=[]
	for id in Rules.CREW_ORDER:
		var row:Control=dash.content.get_node("Crew_"+id)
		var picture:TextureRect=row.get_node("Portrait")
		var atlas:=picture.texture as AtlasTexture
		check("actual_"+id+"_art",atlas!=null and atlas.atlas.get_size()==Vector2(1536,1024) and atlas.filter_clip and not regions.has(atlas.region) and picture.texture==Portraits.portrait(id))
		if atlas!=null:regions.append(atlas.region)
		check("contained_"+id+"_portrait_and_controls",contained(picture,row) and not picture.get_global_rect().intersects(row.get_node("Member").get_global_rect()) and not picture.get_global_rect().intersects(row.get_node("Action").get_global_rect()) and picture.mouse_filter==Control.MOUSE_FILTER_IGNORE)
	check("unknown_identity_never_shows_wrong_portrait",Portraits.portrait("unknown")==null)
	# Use real garage UI actions to hire and assign; seed progression only
	# inside the disposable profile. Preserve exact existing eligibility.
	economy.underground_reputation=500;economy.balance=250000
	dash.show_section("crew");await settle()
	for id in ["rookie","technician","veteran","specialist"]:
		var action:Button=dash.content.get_node("Crew_"+id+"/Action")
		check("can_hire_"+id,not action.disabled and action.text=="HIRE")
		action.pressed.emit();await settle()
		check("actual_hire_"+id,economy.hired_crew.has(id))
	for id in ["rookie","technician","veteran"]:
		dash.content.get_node("Crew_"+id+"/Action").pressed.emit();await settle()
	check("actual_ordered_crew_assignment",economy.preferred_crew==["rookie","technician","veteran"] and dash.content.get_node("Crew_specialist/Action").disabled)
	for size in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=size;await settle(12)
		var all_fit:=true
		for id in Rules.CREW_ORDER:
			var row:Control=dash.content.get_node("Crew_"+id)
			all_fit=all_fit and root.get_visible_rect().grow(1).encloses(row.get_global_rect()) and contained(row.get_node("Action"),row)
		check("crew_rows_visible_"+str(size),all_fit)
		await capture("crew_%dx%d"%[size.x,size.y])
	dash.nav_buttons.resume.pressed.emit();await settle()
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	var board:CanvasLayer=game.authored_map_markers.contact_screen
	game.authored_map_markers._open_contact(contact);await settle()
	check("actual_contract_open",board.is_open,[paused,menu.menu_state,is_instance_valid(board.contracts)])
	if not board.is_open:quit(1);return
	board._select_job(offer_index);await settle()
	var ids:Array=economy.crew_for_offer(board.offers[offer_index])
	check("three_assigned_crew_preview_visible",ids.size()==3 and board.crew_portraits.all(func(pic):return pic.visible and pic.modulate.a<1.0))
	board.crew_toggle.button_pressed=true;await settle()
	check("selected_crew_matches_real_assigned_roster",board.use_hired_crew and board.crew_portraits.all(func(pic):return pic.visible and pic.modulate.a==1.0) and board.crew_portraits[0].texture==Portraits.portrait(ids[0]) and board.crew_portraits[1].texture==Portraits.portrait(ids[1]) and board.crew_portraits[2].texture==Portraits.portrait(ids[2]) and board.description_label.text.contains("Jules"))
	for size in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=size;await settle(12)
		var all_fit:=true
		for pic in board.crew_portraits:all_fit=all_fit and contained(pic,board.frame) and not pic.get_global_rect().intersects(board.crew_toggle.get_global_rect()) and not pic.get_global_rect().intersects(board.risk_selector.get_global_rect())
		check("contract_portraits_visible_"+str(size),all_fit)
		await capture("contact_%dx%d"%[size.x,size.y])
	board.crew_toggle.button_pressed=false;await settle()
	check("turn_off_crew_preserves_previous_assignment_and_quote",not board.use_hired_crew and economy.preferred_crew==ids and board.crew_portraits.all(func(pic):return pic.modulate.a<1.0))
	board._select_job(-1)
	check("no_stale_crew_on_empty_offer",board.crew_portraits.all(func(pic):return not pic.visible))
	board.close_screen()
	print("CREW PORTRAIT UI: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await settle(3);quit(0 if failures==0 else 1)
