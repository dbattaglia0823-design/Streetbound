extends SceneTree
## Real garage and robbery contract UI, not a mocked roster. Capture optional.
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Portraits=preload("res://scripts/ui/crew_portraits.gd")
const Effects=preload("res://scripts/ui/crew_effects_view.gd")
const Mini=preload("res://scripts/robbery/robbery_session.gd")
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
func label_fits(label:Label)->bool:
	var font:=label.get_theme_font("font")
	var size:=label.get_theme_font_size("font_size")
	return font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x<=label.size.x+1.0 and font.get_height(size)<=label.size.y+1.0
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
	var expected_l1:Dictionary={"rookie":"Gross cash +4%","technician":"Minigame +13.6% time","veteran":"Minigame +17.6% time · Rep +3",
		"specialist":"Gross cash +12%","coordinator":"Rep +2 · Contract time +15%","elite":"Minigame +25% time · Gross cash +18% · Rep +3"}
	var quote_offer:=Rules.make_robbery_offer("warehouse","fixture-target","fixture-dropoff")
	var regions:Array[Rect2]=[]
	for id in Rules.CREW_ORDER:
		var row:Control=dash.content.get_node("Crew_"+id)
		var picture:TextureRect=row.get_node("Portrait")
		var atlas:=picture.texture as AtlasTexture
		check("actual_"+id+"_art",atlas!=null and atlas.atlas.get_size()==Vector2(1536,1024) and atlas.filter_clip and not regions.has(atlas.region) and picture.texture==Portraits.portrait(id))
		if atlas!=null:regions.append(atlas.region)
		var effect_label:Label=row.get_node("Effects")
		check("visible_exact_level1_"+id,effect_label.text==expected_l1[id] and label_fits(effect_label) and contained(effect_label,row),effect_label.text)
		var member:Dictionary=Rules.CREW[id]
		# Validate the canonical quote independently against each member's
		# original coefficients for every possible level, including rounding/caps.
		var original:=Rules.configured_reward("robbery",quote_offer)
		for xp in [0,100,200,300,400]:
			var scale:=1.0+.10*float(xp/100)
			var quote:=Rules.crew_quote(quote_offer,[id],{id:xp})
			var gross:=mini(Rules.MAX_PROFILE_CASH,roundi(float(original.cash)*(1.0+minf(float(member.cash)*scale,.35))))
			var cut:=roundi(float(gross)*float(member.cut))
			var hold:=1.0-minf(float(member.speed)*scale,.35)
			check("actual_quote_"+id+"_xp"+str(xp),quote.gross==gross and quote.cut==cut and quote.cash==gross-cut and is_equal_approx(quote.hold_factor,hold) and is_equal_approx(quote.time_factor,1.0+minf(float(member.time)*scale,.25)) and quote.underground_rep==mini(int(Rules.REWARD_LIMITS.underground_rep),int(original.underground_rep)+roundi(float(member.rep)*scale)))
		check("contained_"+id+"_portrait_and_controls",contained(picture,row) and not picture.get_global_rect().intersects(row.get_node("Member").get_global_rect()) and not picture.get_global_rect().intersects(row.get_node("Action").get_global_rect()) and picture.mouse_filter==Control.MOUSE_FILTER_IGNORE)
	check("unknown_identity_never_shows_wrong_portrait",Portraits.portrait("unknown")==null)
	# Use real garage UI actions to hire and assign; seed progression only
	# inside the disposable profile. Preserve exact existing eligibility.
	economy.underground_reputation=500;economy.balance=250000
	dash.show_section("crew");await settle()
	for id in Rules.CREW_ORDER:
		var action:Button=dash.content.get_node("Crew_"+id+"/Action")
		check("can_hire_"+id,not action.disabled and action.text=="HIRE")
		action.pressed.emit();await settle()
		check("actual_hire_"+id,economy.hired_crew.has(id))
	for id in ["rookie","technician","veteran"]:
		dash.content.get_node("Crew_"+id+"/Action").pressed.emit();await settle()
	check("actual_ordered_crew_assignment",economy.preferred_crew==["rookie","technician","veteran"] and dash.content.get_node("Crew_specialist/Action").disabled)
	# Real existing reward settlement advances technician from level 1 to 2;
	# reopening the roster must show the new actual level effect, not the base value.
	economy.hired_crew["technician"]=90
	var settlement:Dictionary=economy.record_driving_contract("crew-ui-level-up-001","crew-ui-fixture::crew-level-up","robbery",quote_offer,["technician"])
	check("actual_completion_advances_crew_level",settlement.result=="completed" and economy.hired_crew["technician"]==115,settlement)
	for id in Rules.CREW_ORDER:
		if id!="technician":economy.hired_crew[id]=400
	dash.show_section("crew");await settle()
	check("level_up_refreshes_technician",dash.content.get_node("Crew_technician/Member").text.ends_with("LV 2") and dash.content.get_node("Crew_technician/Effects").text=="Minigame +15.2% time")
	check("level5_elite_all_bonuses_visible",dash.content.get_node("Crew_elite/Effects").text=="Minigame +38.9% time · Gross cash +25.2% · Rep +4")
	for size in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=size;await settle(12)
		var all_fit:=true
		for id in Rules.CREW_ORDER:
			var row:Control=dash.content.get_node("Crew_"+id)
			var detail:Label=row.get_node("Effects")
			var row_fit:=root.get_visible_rect().grow(1).encloses(row.get_global_rect()) and contained(row.get_node("Action"),row) and contained(detail,row) and label_fits(detail) and not detail.get_global_rect().intersects(row.get_node("Member").get_global_rect()) and not detail.get_global_rect().intersects(row.get_node("Detail").get_global_rect()) and not detail.get_global_rect().intersects(row.get_node("Action").get_global_rect())
			if not row_fit:print("ROW FIT DEBUG ",id," ",detail.text," ",detail.get_global_rect()," font ",detail.get_theme_font("font").get_string_size(detail.text,HORIZONTAL_ALIGNMENT_LEFT,-1,detail.get_theme_font_size("font_size"))," member ",row.get_node("Member").get_global_rect()," info ",row.get_node("Detail").get_global_rect())
			all_fit=all_fit and row_fit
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
	var selected_offer:=Rules.with_robbery_risk(board.offers[offer_index],"standard")
	var expected_tech_time:=Mini.duration(selected_offer,1.0-.132)-Mini.duration(selected_offer)
	var tech_text:String=board.crew_effect_labels[1].text
	check("actual_job_tech_clock_display",tech_text==Effects.effect_text("technician",115,selected_offer) and tech_text.begins_with("Mini +") and is_equal_approx(float(tech_text.trim_prefix("Mini +").trim_suffix("s")),roundf(expected_tech_time*10.0)/10.0),tech_text)
	var current_quote:Dictionary=economy.quote_crew(selected_offer,ids)
	check("contract_actual_crew_quote_net_and_duration",board.payout_label.text.contains(economy.dollars(int(current_quote.cash))) and board.timing_label.text.contains("ROBBERY: %.0fs"%Mini.duration(selected_offer,current_quote.hold_factor)))
	# Highest-level elite/coordinator/specialist verify all long effect lines in the actual board.
	economy.preferred_crew.assign(["elite","coordinator","specialist"])
	board._select_job(offer_index);await settle()
	for i in 3:
		var person:String=economy.preferred_crew[i]
		check("crew_preview_"+person+"_current_offer",board.crew_effect_labels[i].text==Effects.effect_text(person,economy.hired_crew[person],selected_offer) and board.crew_effect_names[i].text.contains(Effects.cut_text(person,economy.hired_crew[person])))
	for size in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=size;await settle(12)
		var all_fit:=true
		for i in 3:
			var title:Label=board.crew_effect_names[i]
			var detail:Label=board.crew_effect_labels[i]
			var fit:=title.visible and detail.visible and label_fits(title) and label_fits(detail) and contained(detail,board.frame) and not detail.get_global_rect().intersects(board.description_label.get_global_rect())
			if not fit:print("CONTRACT FIT DEBUG ",i," ",detail.text," ",detail.size," font ",detail.get_theme_font("font").get_string_size(detail.text,HORIZONTAL_ALIGNMENT_LEFT,-1,detail.get_theme_font_size("font_size"))," title ",title.text," title size ",title.size," desc ",board.description_label.get_global_rect())
			all_fit=all_fit and fit
		for pic in board.crew_portraits:all_fit=all_fit and contained(pic,board.frame) and not pic.get_global_rect().intersects(board.crew_toggle.get_global_rect()) and not pic.get_global_rect().intersects(board.risk_selector.get_global_rect())
		check("contract_portraits_visible_"+str(size),all_fit)
		await capture("contact_%dx%d"%[size.x,size.y])
	board.crew_toggle.button_pressed=false;await settle()
	check("turn_off_crew_preserves_previous_assignment_and_quote",not board.use_hired_crew and economy.preferred_crew==["elite","coordinator","specialist"] and board.crew_portraits.all(func(pic):return pic.modulate.a<1.0))
	board._select_job(-1)
	check("no_stale_crew_on_empty_offer",board.crew_portraits.all(func(pic):return not pic.visible) and board.crew_effect_labels.all(func(label):return not label.visible) and board.description_label.size.y==109)
	board.close_screen()
	print("CREW PORTRAIT UI: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await settle(3);quit(0 if failures==0 else 1)
