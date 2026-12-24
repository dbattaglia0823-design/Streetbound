extends SceneTree
## Actual native adaptive modal and all six public arcade boards. The test
## solver learns only view.tiles/sequence (never hidden puzzle state), clicks
## real rendered buttons, and replays accepted actions in a separate host.
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
const Session=preload("res://scripts/robbery/robbery_session.gd")
var failures:=0
var capture_folder:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
	return ok
func settle(frames:int=3)->void:
	for i in frames:await process_frame
func click(button:Button)->void:
	if not is_instance_valid(button) or button.disabled:return
	var point:=button.get_global_transform_with_canvas()*(button.size*.5)
	for pressed in [true,false]:
		var e:=InputEventMouseButton.new()
		e.position=point;e.global_position=point
		e.button_index=MOUSE_BUTTON_LEFT;e.pressed=pressed
		root.push_input(e,true)
		await process_frame
	await settle()
func press_enter(button:Button)->void:
	button.grab_focus()
	await settle(1)
	for pressed in [true,false]:
		var e:=InputEventKey.new()
		e.keycode=KEY_ENTER;e.physical_keycode=KEY_ENTER;e.pressed=pressed
		root.push_input(e,true)
		await process_frame
	await settle()
func capture(tag:String)->void:
	if capture_folder.is_empty() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	check("gpu_capture_"+tag,not shot.is_empty() and shot.save_png(capture_folder.path_join(tag+".png"))==OK,shot.get_size())
func enabled_tiles(view:Dictionary)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	for tile:Dictionary in view.tiles:
		if not bool(tile.disabled):result.append(tile)
	return result
func choose(view:Dictionary,memory:Dictionary)->int:
	var tiles:=enabled_tiles(view)
	var kind:=str(view.kind)
	var sequence:Array=view.sequence
	var wanted:=-1
	match kind:
		"generic":wanted=int(sequence[0])
		"convenience":wanted=int(sequence[int(view.progress)])
		"pawn":
			if str(view.phase)=="reveal":
				memory.pawn=sequence.duplicate()
				return 6
			wanted=int(memory.pawn[int(view.progress)])
		"jewelry":
			return int(tiles[0].id) if not tiles.is_empty() else -1
		"warehouse":
			var left:int=int(view.goal)-int(view.value)
			var available:Array[Dictionary]=[]
			for tile in tiles:
				if not bool(tile.selected):available.append(tile)
			for mask in range(1,1<<available.size()):
				var total:=0
				var first:=-1
				for i in available.size():
					if (mask&(1<<i))!=0:
						total+=int(available[i].label)
						if first<0:first=int(available[i].id)
				if total==left:return first
			return -1
		"bank":
			if not memory.has("known"):memory.known={}
			var known:Dictionary=memory.known
			for tile:Dictionary in view.tiles:
				if int(tile.symbol)>=0:known[int(tile.id)]=int(tile.symbol)
			var first:=int(memory.get("first",-1))
			if first>=0:
				var next:=-1
				for tile in tiles:
					if int(tile.id)!=first and known.has(int(tile.id)) and int(known[int(tile.id)])==int(known.get(first,-2)):
						next=int(tile.id);break
				if next<0:
					for tile in tiles:
						if int(tile.id)!=first and not known.has(int(tile.id)):next=int(tile.id);break
				if next<0:
					for tile in tiles:
						if int(tile.id)!=first:next=int(tile.id);break
				memory.first=-1
				return next
			for a in tiles:
				for b in tiles:
					if int(a.id)!=int(b.id) and known.has(int(a.id)) and known.has(int(b.id)) and known[int(a.id)]==known[int(b.id)]:
						memory.first=int(a.id);return int(a.id)
			for tile in tiles:
				if not known.has(int(tile.id)):
					memory.first=int(tile.id);return int(tile.id)
			return -1
	for tile in tiles:
		if int(tile.symbol)==wanted:return int(tile.id)
	return -1

func layout_ok(popup:CanvasLayer,tag:String,challenge:bool)->bool:
	var score:Label=popup.score_label
	var header:HBoxContainer=score.get_parent()
	var expected:=score.get_theme_font("font").get_string_size(score.text,HORIZONTAL_ALIGNMENT_LEFT,-1,score.get_theme_font_size("font_size")).x
	var panel:Rect2=popup.root_panel.get_global_rect()
	var visible_rect:=root.get_visible_rect()
	var board:Control=popup.challenge_grid if challenge else popup.loot_grid
	var board_rect:Rect2=board.get_global_rect() if is_instance_valid(board) else Rect2()
	var work_rect:Rect2=popup.work_scroll.get_global_rect()
	var ok:=visible_rect.grow(1).encloses(panel) and visible_rect.grow(1).encloses(popup.exit_button.get_global_rect())
	ok=ok and score.size.x>=expected-1.0 and score.get_line_count()==1 and header.size.y<45
	ok=ok and is_instance_valid(board) and work_rect.grow(2).encloses(board_rect) and popup.content.size.y>100
	ok=ok and is_instance_valid(popup.bag_items) and popup.root_body.get_global_rect().grow(1).encloses(popup.drop_panel.get_global_rect())
	if challenge:
		var ready:=popup.root_panel.find_child("Challenge6",true,false) as Button
		if str(popup.session.tier)=="pawn" and str(popup.session.challenge_view().phase)=="reveal":
			ok=ok and is_instance_valid(ready) and work_rect.grow(2).encloses(ready.get_global_rect())
	return check(tag,ok,[panel,board_rect,work_rect,visible_rect,score.size.x,expected,score.get_line_count(),header.size.y,popup.root_body.get_global_rect(),popup.drop_panel.get_global_rect(),popup.exit_button.get_global_rect()])

func solve(popup:CanvasLayer,host:RefCounted,tag:String)->bool:
	var memory:Dictionary={}
	var actions:=0
	while is_instance_valid(popup) and str(popup.session.challenge_view().get("phase",""))!="complete" and actions<80:
		var view:Dictionary=popup.session.challenge_view()
		var id:=choose(view,memory)
		var tile:=popup.root_panel.find_child("Challenge%d"%id,true,false) as Button
		if not check(tag+"_public_tile_%d"%actions,id>=0 and is_instance_valid(tile) and not tile.disabled,[id,view.phase]):return false
		var before:Dictionary=view
		await click(tile)
		actions+=1
		if not check(tag+"_actual_click_changes_view_%d"%actions,is_instance_valid(popup) and popup.session.challenge_view()!=before):return false
		if not check(tag+"_host_view_replays_%d"%actions,popup.session.challenge_view()==host.challenge_view()):return false
	return check(tag+"_solves_from_visible_tiles",is_instance_valid(popup) and str(popup.session.challenge_view().get("phase",""))=="complete" and host.challenge_view().phase=="complete" and is_instance_valid(popup.loot_grid),actions)

func modal_timing()->void:
	if DisplayServer.get_name()=="headless":return
	root.size=Vector2i(1440,900)
	await settle(5)
	var popup=RobberyPopup.new()
	root.add_child(popup)
	check("timing_dense_warehouse_modal",popup.start({"robbery_tier":"warehouse"},15000,71,1.0,"Cargo Collection",true,650))
	await settle(6)
	var refresh_before:int=popup.refresh_count
	await settle(12)
	check("idle_timer_does_not_rebuild_board",popup.refresh_count==refresh_before)
	var frames:Array[float]=[]
	var last:Array[int]=[Time.get_ticks_usec()]
	var measure:=func()->void:
		var now:=Time.get_ticks_usec()
		frames.append(float(now-last[0])/1000.0)
		last[0]=now
	RenderingServer.frame_post_draw.connect(measure)
	var start:=Time.get_ticks_msec()
	var actions:=0
	var memory:Dictionary={}
	while Time.get_ticks_msec()-start<10500 and is_instance_valid(popup) and not popup.session.ended:
		var button:Button
		var view:Dictionary=popup.session.challenge_view()
		if str(view.phase)!="complete":
			button=popup.root_panel.find_child("Challenge%d"%choose(view,memory),true,false) as Button
		elif not popup.session.bag.is_empty():
			var id:String=popup.session.bag[0].id
			button=popup.root_panel.find_child("Bag"+id.replace(":","_"),true,false) as Button
		elif not popup.session.stations[popup.session.index].items.is_empty():
			var id:String=popup.session.stations[popup.session.index].items[0].id
			button=popup.root_panel.find_child("Loot"+id.replace(":","_"),true,false) as Button
		if is_instance_valid(button) and not button.disabled:
			await click(button);actions+=1
		await create_timer(.13,true,false,true).timeout
	RenderingServer.frame_post_draw.disconnect(measure)
	frames.sort()
	if not frames.is_empty():
		print("ROBBERY MODAL TIMING: ",JSON.stringify({"frames":frames.size(),"actions":actions,"elapsed_ms":Time.get_ticks_msec()-start,"p50_ms":frames[mini(frames.size()-1,ceili(frames.size()*.5)-1)],"p95_ms":frames[mini(frames.size()-1,ceili(frames.size()*.95)-1)],"p99_ms":frames[mini(frames.size()-1,ceili(frames.size()*.99)-1)]}))
	check("actual_active_modal_timing",frames.size()>30 and actions>5)
	if is_instance_valid(popup):
		await click(popup.exit_button)
		await settle()
		check("dismissal_frees_modal",not is_instance_valid(popup) and not paused)

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	capture_folder=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not capture_folder.is_empty():DirAccess.make_dir_recursive_absolute(capture_folder)
	if "--world-background" in OS.get_cmdline_user_args():
		var game:Node=load("res://scenes/main.tscn").instantiate()
		root.add_child(game)
		await settle(24)
		check("actual_published_drive_backdrop",is_instance_valid(game) and game.ground.initialization_complete)
	for dims in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=dims
		await settle(6)
		for tier in ["generic","convenience","warehouse","jewelry","pawn","bank"]:
			var tag:="%s_%dx%d"%[tier,dims.x,dims.y]
			var offer:Dictionary={"kind":"robbery"} if tier=="generic" else {"robbery_tier":tier}
			if tier=="bank":offer.robbery_risk="maximum"
			var maximum:=250000 if tier=="bank" else 10000
			var capacity:=650 if tier=="bank" else 220
			var pause_world:bool=dims.x==1440
			var popup=RobberyPopup.new()
			root.add_child(popup)
			check(tag+"_modal",popup.start(offer,maximum,71,1.0,"Blackline Exchange" if tier=="bank" else "Collection Site",pause_world,capacity) and paused==pause_world)
			var host=Session.new()
			host.begin(offer,maximum,71,1.0,capacity)
			var observed:Array=[]
			popup.action_performed.connect(func(action:String,value:Variant)->void:observed.append(host.apply_action(action,value)))
			await settle(5)
			layout_ok(popup,tag+"_challenge_fits",true)
			check(tag+"_initial_focus_on_board",root.gui_get_focus_owner()!=null and str(root.gui_get_focus_owner().name).begins_with("Challenge"))
			await capture("Board_"+tag)
			if not await solve(popup,host,tag):
				if is_instance_valid(popup):popup.cancel()
				await settle()
				continue
			layout_ok(popup,tag+"_loot_fits",false)
			var item_id:String=popup.session.stations[0].items[0].id
			var loot:=popup.root_panel.find_child("Loot"+item_id.replace(":","_"),true,false) as Button
			check(tag+"_actual_available_item",is_instance_valid(loot) and not loot.disabled)
			if is_instance_valid(loot):
				# Exact drag payload remains accepted by real cargo drop target.
				var drag:Dictionary={"robbery_item":item_id,"source":popup.get_instance_id()}
				check(tag+"_drag_contract",popup.drop_panel._can_drop_data(Vector2.ZERO,drag))
				if tier=="generic":await press_enter(loot)
				else:await click(loot)
			check(tag+"_collection_and_bag_meter",popup.session.used()>0 and popup.bag_meter.value==popup.session.used() and "KG" in popup.bag_label.text and popup.session.capacity==capacity and popup.session.cash()==host.cash())
			check(tag+"_visible_feedback",popup.feedback_label.text.begins_with("+ $"))
			await capture("Loot_"+tag)
			var returned:=popup.root_panel.find_child("Bag"+item_id.replace(":","_"),true,false) as Button
			check(tag+"_return_control",is_instance_valid(returned))
			if is_instance_valid(returned):await click(returned)
			check(tag+"_return_replays",popup.session.cash()==0 and host.cash()==0)
			var final_index:int=popup.session.stations.size()-1
			var tab:=popup.root_panel.find_child("Station%d"%final_index,true,false) as Button
			check(tag+"_navigation_available",is_instance_valid(tab) and not tab.disabled)
			if is_instance_valid(tab):await click(tab)
			check(tag+"_station_steps_replay",popup.session.index==final_index and host.index==final_index and observed.all(func(ok:bool)->bool:return ok))
			var results:Array=[]
			popup.finished.connect(func(fraction:float,_elapsed:float)->void:results.append(fraction))
			await click(popup.exit_button)
			check(tag+"_actual_finish_once",results.size()==1 and not paused)
			await settle()
	# Existing pause ownership and authoritative timeout remain intact.
	paused=true
	var prior_popup=RobberyPopup.new()
	root.add_child(prior_popup)
	check("previous_pause_owned",prior_popup.start({"kind":"robbery"},1000,7,1.0,"Prior Pause",true,80))
	prior_popup.cancel()
	await settle()
	check("cancel_restores_prior_pause",paused)
	paused=false
	var timeout_popup=RobberyPopup.new()
	root.add_child(timeout_popup)
	check("timeout_popup_valid",timeout_popup.start({"kind":"robbery"},1000,7,1.0,"Timer",false,80))
	var terminal:Array=[]
	timeout_popup.finished.connect(func(fraction:float,elapsed:float)->void:terminal.append([fraction,elapsed]))
	timeout_popup.session.remaining=.01
	timeout_popup._process(.02)
	await settle()
	check("actual_timer_finishes_once",terminal.size()==1 and not paused)
	if "--timing" in OS.get_cmdline_user_args():await modal_timing()
	print("ROBBERY POPUP LAYOUT: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
