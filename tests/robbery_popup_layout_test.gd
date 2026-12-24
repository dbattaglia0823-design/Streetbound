extends SceneTree
## Popup visual/layout regression. No changes to scoring or gameplay rules.
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
const Session=preload("res://scripts/robbery/robbery_session.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var screenshot_folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	for dims in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=dims
		for i in 4:await process_frame
		var popup:CanvasLayer=RobberyPopup.new()
		root.add_child(popup)
		check("popup_opens_at_"+str(dims),popup.start({"robbery_tier":"bank","robbery_risk":"maximum"},250000,42,1.0,"Blackline Exchange Bank",true,650))
		for i in 8:await process_frame
		var score:Label=popup.score_label
		var header:HBoxContainer=score.get_parent()
		var font:Font=score.get_theme_font("font")
		var size:int=score.get_theme_font_size("font_size")
		var expected:=font.get_string_size(score.text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
		check("full_score_width_"+str(dims),score.size.x>=expected-1.0, [score.size.x,expected,score.text])
		check("compact_single_line_header_"+str(dims),score.get_line_count()==1 and header.size.y<45 and score.autowrap_mode==TextServer.AUTOWRAP_OFF, header.size)
		check("body_and_loot_controls_remain_visible_"+str(dims),popup.content.size.y>100 and is_instance_valid(popup.bag_items),popup.content.size)
		if not screenshot_folder.is_empty() and DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			var image:=root.get_texture().get_image()
			check("gpu_layout_capture_"+str(dims),not image.is_empty() and image.save_png(screenshot_folder.path_join("Robbery_Popup_%dx%d.png"%[dims.x,dims.y]))==OK,image.get_size())
		popup.cancel()
		for i in 3:await process_frame
	# Drive the actual rendered controls for all six profiles, checking that
	# the same accepted actions reproduce the result in a separate host model.
	root.size=Vector2i(960,600)
	for tier in ["generic","warehouse","convenience","jewelry","pawn","bank"]:
		var offer:Dictionary={"kind":"robbery"} if tier=="generic" else {"robbery_tier":tier}
		var popup=RobberyPopup.new()
		root.add_child(popup)
		check(tier+"_modal",popup.start(offer,10000,71,1.0,"Test Collection",false,220))
		var host=Session.new()
		host.begin(offer,10000,71,1.0,220)
		var observed:Array=[]
		popup.action_performed.connect(func(action:String,value:Variant)->void:
			observed.append(host.apply_action(action,value)))
		await settle()
		if tier=="bank":
			for i in popup.session.circuit.size():
				while popup.session.circuit[i]!=popup.session.targets[i]:
					var signal_tile:=popup.root_panel.find_child("Signal%d"%i,true,false) as Button
					signal_tile.grab_focus()
					# The focused button remains in the same logical slot after redraw.
					signal_tile.pressed.emit()
					await settle()
					if not popup.session.unlocked:
						check("bank_signal_focus_restored",get_root().gui_get_focus_owner()!=null and get_root().gui_get_focus_owner().name=="Signal%d"%i)
			check("bank_unlocks_both_models",popup.session.unlocked and host.unlocked)
		while int(popup.session.stations[0].hits)>0:
			var gate:=popup.root_panel.find_child("Interact",true,false) as Button
			check(tier+"_gate_button",is_instance_valid(gate) and not gate.disabled)
			if not is_instance_valid(gate):break
			gate.pressed.emit()
			await settle()
		var item_id:String=popup.session.stations[0].items[0].id
		var loot:=popup.root_panel.find_child("Loot"+item_id.replace(":","_"),true,false) as Button
		check(tier+"_actual_available_item",is_instance_valid(loot) and not loot.disabled)
		if is_instance_valid(loot):
			loot.grab_focus()
			if tier=="generic":
				var key:=InputEventKey.new()
				key.keycode=KEY_ENTER
				key.pressed=true
				root.push_input(key)
				key.pressed=false
				root.push_input(key)
			else:loot.pressed.emit()
			await settle()
		check(tier+"_collection_and_bag_meter",popup.session.used()>0 and popup.bag_meter.value==popup.session.used() and "KG" in popup.bag_label.text and popup.session.capacity==220 and popup.session.cash()==host.cash())
		check(tier+"_feedback",popup.feedback_label.text.begins_with("+ $"))
		if not screenshot_folder.is_empty() and DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			var shot:=root.get_texture().get_image()
			check(tier+"_gpu_collection",not shot.is_empty() and shot.save_png(screenshot_folder.path_join("Collection_"+tier+".png"))==OK)
		var returned:=popup.root_panel.find_child("Bag"+item_id.replace(":","_"),true,false) as Button
		check(tier+"_return_control",is_instance_valid(returned))
		if is_instance_valid(returned):returned.pressed.emit()
		await settle()
		check(tier+"_return_replays",popup.session.cash()==0 and host.cash()==0)
		var final_index:int=popup.session.stations.size()-1
		var tab:=popup.root_panel.find_child("Station%d"%final_index,true,false) as Button
		tab.pressed.emit()
		await settle()
		check(tier+"_station_jump_replays_existing_steps",popup.session.index==final_index and host.index==final_index and observed.all(func(ok:bool)->bool:return ok))
		check(tier+"_all_cards_fit",popup.loot_grid.get_global_rect().end.x<=popup.root_body.get_global_rect().end.x and popup.exit_button.get_global_rect().end.y<=root.get_visible_rect().size.y+1.0)
		var finished_results:Array=[]
		popup.finished.connect(func(fraction:float,_elapsed:float)->void:finished_results.append(fraction))
		popup.exit_button.pressed.emit()
		check(tier+"_finish_once",finished_results.size()==1 and not paused)
		await settle()
	print("ROBBERY POPUP LAYOUT: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)

func settle()->void:
	for i in 4:await process_frame
