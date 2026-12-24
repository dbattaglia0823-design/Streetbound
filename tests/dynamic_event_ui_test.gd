extends SceneTree
## UI-only fixture for the manager snapshot and explicit token contracts.
## Uses actual native Haven Reach runtime, original atlas, waypoint planner,
## contact board and race entry card; no gameplay scheduler/payout mocks
## are presented as real settled runs.
const Publication=preload("res://scripts/world/world_publication.gd")
const View=preload("res://scripts/ui/dynamic_event_view.gd")
const Contact=preload("res://scripts/ui/contact_contract_screen.gd")
const RaceStrip=preload("res://scripts/ui/race_status_strip.gd")
class RotationFixture extends Node:
	var row:Dictionary={}
	func snapshot()->Dictionary:return row.duplicate(true)
class ContactFixture extends Node2D:
	var row:Dictionary={}
	var last_token:=""
	var lock:=""
	var result:="rejected"
	func robbery_availability(_offer:Dictionary)->Dictionary:return {"available":true,"rotating":false}
	func offer_lock_reason(_contact:Dictionary,_offer:Dictionary)->String:return lock
	func dynamic_offer(_contact:Dictionary,offer:Dictionary)->Dictionary:
		return row.duplicate(true) if str(offer.id)==str(row.get("offer_id","")) else {}
	func dynamic_offer_notice(_contact:Dictionary,_offer:Dictionary)->String:
		return "LIVE 04:32 • HEAT 4/5 • +50% cash, driver XP, car XP, rep • Better parts"
	func try_start_offer(_contact:Dictionary,_offer:Dictionary,_risk:="standard",_crew:=false,token:="")->Dictionary:
		last_token=token
		return {"result":result,"message":"Bonus rotation expired. Standard contract remains available."}
class RaceFixture extends Node:
	var world:Node2D
	var row:Dictionary={}
	var displayed:=""
	var started:=""
	var ready_to_start:=true
	func can_stage()->bool:return ready_to_start
	func dynamic_race_offer()->Dictionary:return row.duplicate(true)
	func dynamic_race_notice()->String:return "LIVE 04:32 • HEAT 4/5\n+50% cash / driver XP / car XP / rep\nBetter parts • Standard race available"
	func set_dynamic_race_displayed(id:String)->void:displayed=id
	func dynamic_start_feedback()->String:return ""
	func start_race(token:String="")->bool:started=token;return true
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:=5)->void:
	for i in n:await process_frame
func motion(at:Vector2)->void:
	var e:=InputEventMouseMotion.new();e.position=at;e.global_position=at
	root.push_input(e,true);await frames(2)
func click(at:Vector2)->void:
	await motion(at)
	for down in [true,false]:
		var e:=InputEventMouseButton.new();e.button_index=MOUSE_BUTTON_LEFT;e.pressed=down;e.position=at;e.global_position=at
		root.push_input(e,true);await frames(2)
func center(control:Control)->Vector2:
	return control.get_global_transform_with_canvas()*(control.size*.5)
func capture(filename:String)->void:
	if "--capture" not in OS.get_cmdline_user_args() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var out:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not out.is_empty():check("capture_"+filename,root.get_texture().get_image().save_png(out.path_join(filename))==OK)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var descriptor:Dictionary=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	set_meta("streetbound_test_drive_archive",descriptor.archive)
	set_meta("streetbound_test_drive_map",descriptor.id)
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(descriptor.archive))
	var race:Dictionary=data.editor_races[0]
	var contact:Dictionary={}
	for raw in data.editor_markers:
		var m:Dictionary=raw.get("marker",raw)
		if str(m.get("id",""))=="marker-campaign-robbery-contact":contact=m;break
	var point:=Vector2(float(race.points[0].x),float(race.points[0].y))
	var fixture:=RotationFixture.new()
	fixture.row={"id":"haven-dynamic:12345:race:"+str(race.id),"kind":"race","target_id":race.id,"name":race.name,"position_m":point,"layer":0,"remaining_ms":272000,"heat":4,"state":"available"}
	root.add_child(fixture);fixture.add_to_group("dynamic_events")
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(40)
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var wallet=game.vehicle_ownership
	game.vehicle.set_physics_process(false)
	if not check("actual Haven map UI loaded",is_instance_valid(hud) and str(game.ground.data.editor_world_id)==View.WORLD_ID):quit(1);return
	hud._poll_dynamic_event()
	await frames()
	check("live notice shows countdown heat and complete bonus",hud._dynamic_notice.visible and "04:32" in hud._dynamic_title.text and "HEAT 4" in hud._dynamic_title.text and "+50%" in hud._dynamic_bonus.text and "Better parts" in hud._dynamic_bonus.text)
	check("live marker visible in miniature data",hud.mini_view.activity_overlay.dynamic_event.id==fixture.row.id)
	check("non-Haven and invalid snapshots fail closed",View.normalized(fixture.row,"testing",Vector2(2400,1800)).is_empty() and View.normalized(fixture.row.merged({"position_m":Vector2.INF},true),View.WORLD_ID,Vector2(2400,1800)).is_empty())
	await capture("Streetbound_Live_Event_HUD.png")
	root.size=Vector2i(960,600);await frames(8)
	await capture("Streetbound_Live_Event_Compact.png")
	root.size=Vector2i(1440,900);await frames(8)
	hud.large=true
	await frames()
	hud._poll_dynamic_event()
	hud._refresh_atlas()
	await frames()
	check("atlas keeps ordinary rows and adds distinct live row",hud.atlas_rows[0].get("dynamic_event_id","")==fixture.row.id and hud.atlas_rows.any(func(row):return row.category=="Garages" and not row.has("dynamic_event_id")))
	# Countdown changes do not rebuild/recreate the actual destination button.
	var old_button:Button=hud._dynamic_atlas_button
	fixture.row.remaining_ms=240000
	hud._poll_dynamic_event()
	check("timer updates same atlas button",hud._dynamic_atlas_button==old_button and "04:00" in old_button.text)
	hud.full_view.focus_on(point,hud.full_view.fit_scale*5)
	await frames()
	var at:Vector2=hud.full_view.get_global_transform_with_canvas()*hud.full_view.activity_overlay.mapped(point)
	await motion(at)
	check("actual map hover shows live bonus details",hud.atlas_detail.text.begins_with("LIMITED-TIME") and "04:00" in hud.atlas_detail.text)
	await click(at)
	check("actual live map click sets canonical waypoint",hud.waypoints.destination_m==point and hud.waypoints.destination_layer==0 and hud.waypoints.destination_name==View.title(fixture.row))
	await capture("Streetbound_Live_Event_Atlas.png")
	fixture.row.state="claimed";hud._poll_dynamic_event()
	check("claimed event shown in progress not open",hud.dynamic_event.state=="claimed" and "IN PROGRESS" in hud._dynamic_atlas_button.text)
	fixture.row.remaining_ms=0;hud._poll_dynamic_event()
	check("expired event removes both map glyph and only its GPS",hud.dynamic_event.is_empty() and hud.mini_view.activity_overlay.dynamic_event.is_empty() and not hud.waypoints.active and hud.atlas_rows.all(func(row):return not row.has("dynamic_event_id")))
	hud.large=false;await frames()
	fixture.row={"id":"haven-dynamic:12346:robbery:"+str(contact.id)+"/job_convenience/fixture-site","kind":"robbery","target_id":str(contact.id)+"/job_convenience/fixture-site","offer_id":"job_convenience","contact_id":contact.id,"name":"Convenience Store Robbery","position_m":Vector2(float(contact.x),float(contact.y)),"layer":0,"remaining_ms":272000,"heat":4,"state":"available"}
	hud._poll_dynamic_event()
	check("robbery marker routes contact not unspecified site",hud.dynamic_event.position_m==Vector2(float(contact.x),float(contact.y)))
	var contracts:=ContactFixture.new();contracts.row=fixture.row.duplicate(true);root.add_child(contracts)
	var board:=Contact.new();board.contracts=contracts;board.economy=wallet;board.world_id=View.WORLD_ID;root.add_child(board)
	check("real contact board opens at canonical contact",board.open_contact(contact))
	await frames()
	check("explicit bonus contact option, standard preserved",board.dynamic_bonus_button.visible and board.dynamic_notice_label.visible and board.accept_button.text=="STANDARD" and "BASE" in board.payout_label.text)
	await capture("Streetbound_Live_Robbery_Contact.png")
	board.accept_button.pressed.emit()
	check("standard contact sends no dynamic token",contracts.last_token.is_empty())
	board._select_job(0)
	contracts.row={}
	board.dynamic_bonus_button.pressed.emit()
	check("stale displayed bonus token submitted, no silent normal fallback",contracts.last_token==fixture.row.id and "expired" in board.feedback_label.text.to_lower() and not board.dynamic_bonus_button.visible)
	contracts.row=fixture.row.duplicate(true);contracts.lock="LOCKED"
	board._select_job(0)
	check("locked offer never promotes actionable bonus",not board.dynamic_bonus_button.visible and board.accept_button.disabled)
	board.close_screen()
	var host:=RaceFixture.new();host.world=game.ground;host.row={"id":"fixture-race-card"};root.add_child(host)
	var layer:=CanvasLayer.new();root.add_child(layer)
	var strip:=RaceStrip.new();layer.add_child(strip)
	var course:=PackedVector2Array()
	var distance:=0.0
	for p in race.points:
		var current:=Vector2(float(p.x),float(p.y))
		if not course.is_empty():distance+=current.distance_to(course[-1])
		course.append(current)
	strip.configure_event(host,{"title":race.name,"type":"Point to Point","distance_m":distance,"route":course,"rewards":"BASE PRIZES"})
	strip.set_status("idle",true,"")
	await frames()
	var card:PanelContainer=strip.start_panel
	check("race card displays explicit live and standard starts",card.visible and card.dynamic_notice.visible and card.start_button.text.begins_with("START LIVE") and card.standard_start_button.visible and host.displayed=="fixture-race-card")
	await capture("Streetbound_Live_Race_Start.png")
	card.standard_start_button.pressed.emit()
	check("standard race sends empty token",host.started.is_empty())
	card.start_button.pressed.emit()
	check("live race sends displayed token",host.started=="fixture-race-card")
	strip.dismiss()
	check("hidden race card clears displayed shortcut token",host.displayed.is_empty())
	strip.restore();host.row={};card.update_eligibility()
	check("expired race falls back to ordinary visible option",not card.dynamic_notice.visible and not card.standard_start_button.visible and not card.start_button.text.contains("LIVE"))
	root.size=Vector2i(960,600);await frames()
	check("compact map notice stays inside HUD status stack",hud._dynamic_notice.size.x<=320.0 and hud._dynamic_notice.size.y<=140.0,[hud._dynamic_notice.size,root.size])
	# The production scene also has the real scheduler. Remove only the
	# presentation fixture, choose an isolated canonical epoch, and verify
	# its actual snapshot reaches native HUD/atlas without mock data.
	fixture.remove_from_group("dynamic_events")
	if is_instance_valid(board):board.queue_free()
	if is_instance_valid(layer):layer.queue_free()
	if is_instance_valid(host):host.queue_free()
	await frames()
	var director:Node=game.dynamic_events
	var slot:=1000000
	while director._candidate_for_slot(slot).get("target_id","")!="race-hr-rookie" and slot<1000256:slot+=2
	check("real_director_enabled_and_founders_slot",director.enabled and slot<1000256)
	var epoch:int=slot*director.slot_seconds*1000+1000
	check("real_director_isolated_clock",director.set_test_clock(func()->Array:return [epoch,1000]))
	hud._poll_dynamic_event()
	await frames()
	var real:Dictionary=director.snapshot()
	check("real_director_hud_exact_id_reward_heat",not real.is_empty() and hud.dynamic_event.id==real.id and hud.dynamic_event.target_id=="race-hr-rookie" and "HEAT 2" in hud._dynamic_title.text and "+50%" in hud._dynamic_bonus.text)
	root.size=Vector2i(1440,900);await frames()
	await capture("Streetbound_Real_Dynamic_HUD.png")
	hud.large=true;await frames()
	hud._poll_dynamic_event();hud._refresh_atlas();await frames()
	hud.full_view.focus_on(real.position_m,hud.full_view.fit_scale*5)
	await frames()
	check("real_director_atlas_canonical_position",hud.atlas_rows[0].dynamic_event_id==real.id and hud.full_view.activity_overlay.dynamic_event.position_m==real.position_m and not hud.atlas_detail.text.begins_with("Bonus event expired"))
	var live_at:Vector2=hud.full_view.get_global_transform_with_canvas()*hud.full_view.activity_overlay.mapped(real.position_m)
	await motion(live_at)
	check("real_director_atlas_actual_hover",hud.atlas_detail.text.begins_with("LIMITED-TIME") and "HEAT 2/5" in hud.atlas_detail.text)
	await capture("Streetbound_Real_Dynamic_Atlas.png")
	print("DYNAMIC EVENT UI: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
