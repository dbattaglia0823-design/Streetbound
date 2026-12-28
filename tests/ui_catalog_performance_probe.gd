extends SceneTree
## Real rendered title → default Play → authored sport dealership → garage
## and full pause catalog scroll. Synthetic owned cars only in isolated QA.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
var samples:Dictionary={}
var capturedir:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures+=1
func settle(n:int)->void:
	for i in n:await RenderingServer.frame_post_draw
func stamp()->int:return Time.get_ticks_usec()
func quant(a:Array,p:float)->float:return a[mini(a.size()-1,ceili(p*a.size())-1)]
func summarize(label:String,frames:Array)->void:
	frames.sort()
	var total:=0.0
	for time in frames:total+=float(time)
	var tail:=0.0
	var count:=maxi(1,ceili(frames.size()*.01))
	for i in range(frames.size()-count,frames.size()):tail+=float(frames[i])
	samples[label]={"frames":frames.size(),"mean_ms":total/frames.size(),"overall_fps":1000.0*frames.size()/total,"p50_ms":quant(frames,.5),"p95_ms":quant(frames,.95),"p99_ms":quant(frames,.99),"one_percent_low_fps":1000.0/(tail/count),"max_ms":frames.back()}
func trace(label:String,n:int,step:Callable=Callable())->void:
	var frames:Array=[]
	var last:=stamp()
	for i in n:
		if step.is_valid():step.call(i)
		await RenderingServer.frame_post_draw
		var current:=stamp()
		frames.append((current-last)/1000.0)
		last=current
	summarize(label,frames)
func capture(tag:String)->void:
	if capturedir.is_empty():return
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	check("capture_"+tag,img.save_png(capturedir.path_join(tag+".png"))==OK)
func visible_fill(label:String,container:ScrollContainer,items:Callable,button_key:String,image_key:String)->void:
	var begin:=stamp()
	var first:=-1.0
	var full:=-1.0
	var visible:=0
	var loaded:=0
	while stamp()-begin<2500000:
		var region:=container.get_global_rect()
		visible=0;loaded=0
		for item:Dictionary in items.call():
			var card:Control=item[button_key]
			if card.visible and region.intersects(card.get_global_rect()):
				visible+=1
				if item[image_key].texture!=null:loaded+=1
		var elapsed:=(stamp()-begin)/1000.0
		if loaded>0 and first<0:first=elapsed
		if visible>0 and loaded==visible:
			full=elapsed;break
		await RenderingServer.frame_post_draw
	samples[label]={"first_ms":first,"full_ms":full,"visible":visible,"loaded":loaded}
	check(label+"_all_art_present",visible>0 and loaded==visible)
func move_to(game:Node,marker:Dictionary)->void:
	Grid.teleport(game.vehicle,Grid.pose(Vector2(float(marker.x),float(marker.y)),Vector2.RIGHT))
	game.vehicle.linear_velocity=Vector2.ZERO
	await settle(8)
func latency(label:String,action:Callable)->void:
	var start:=stamp()
	action.call()
	var returned:=stamp()
	await RenderingServer.frame_post_draw
	samples[label]={"sync_ms":(returned-start)/1000.0,"visible_ms":(stamp()-start)/1000.0}
func _run()->void:
	if DisplayServer.get_name()=="headless":printerr("FAIL rendered benchmark only");quit(1);return
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or not OS.get_user_data_dir().contains("Streetbound_UI_Perf_QA"):
		printerr("FAIL isolated QA profile required");quit(1);return
	capturedir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not capturedir.is_empty():DirAccess.make_dir_recursive_absolute(capturedir)
	root.size=Vector2i(1440,900)
	Engine.max_fps=120
	change_scene_to_file("res://scenes/title_menu.tscn")
	await settle(12)
	var start:=stamp()
	var title:=current_scene
	title.actions.single_player.pressed.emit()
	if is_instance_valid(title.starter_screen):title.starter_buttons["mazda-rx-8"].pressed.emit()
	var game:Node
	while stamp()-start<30000000:
		await RenderingServer.frame_post_draw
		if current_scene!=title and is_instance_valid(current_scene) and current_scene.get("quick_upgrades")!=null:
			game=current_scene;break
	check("title_actual_play",is_instance_valid(game))
	if not is_instance_valid(game):quit(1);return
	samples["title_to_play_ms"]=(stamp()-start)/1000.0
	await settle(30)
	var dealership:Dictionary={}
	var garage:Dictionary={}
	for marker:Dictionary in game.authored_map_markers.markers:
		if marker.name=="Sport Dealership":dealership=marker
		if marker.name=="Main Garage":garage=marker
	check("actual_markers",not dealership.is_empty() and not garage.is_empty())
	if dealership.is_empty() or garage.is_empty():quit(1);return
	game.living_world.seconds=43200.0
	await move_to(game,dealership)
	var dealer:Node=game.dealership_menu
	await latency("dealer_cold",game.authored_map_markers.activate)
	check("real_large_showroom_open",dealer.overlay.visible and dealer.cards.size()>=50)
	if not dealer.overlay.visible:quit(1);return
	await visible_fill("dealer_first_visible_art",dealer.scroll,func():return dealer.cards,"panel","picture")
	await trace("dealer_cold_scroll",70,func(i:int):dealer.scroll.scroll_vertical=roundi(dealer.scroll.get_v_scroll_bar().max_value*float(i)/70.0))
	dealer.scroll.scroll_vertical=0
	await settle(15)
	await capture("dealer")
	dealer.close_menu()
	await settle(8)
	for j in (1 if "--scroll-only" in OS.get_cmdline_user_args() else 3):
		await latency("dealer_warm_"+str(j),game.authored_map_markers.activate)
		check("dealer_reopen_"+str(j),dealer.overlay.visible and dealer.cards.size()>=50)
		await trace("dealer_warm_scroll_"+str(j),50,func(i:int):dealer.scroll.scroll_vertical=roundi(dealer.scroll.get_v_scroll_bar().max_value*float(i)/50.0))
		dealer.close_menu()
		await settle(8)
	var economy=game.vehicle_ownership
	for i in 32:economy.owned[str(Catalog.all()[i].id)]=true
	await move_to(game,garage)
	var selector:=game.get_node("VehicleSelector")
	await latency("garage_cold",selector.open_menu)
	check("garage_open",selector.overlay.visible and selector.cards.size()>=32)
	if not selector.overlay.visible:quit(1);return
	await visible_fill("garage_first_visible_art",selector.scroll,func():return selector.cards,"button","preview")
	await trace("garage_scroll",60,func(i:int):selector.scroll.scroll_vertical=roundi(selector.scroll.get_v_scroll_bar().max_value*float(i)/60.0))
	selector.scroll.scroll_vertical=0
	await settle(15);await capture("garage")
	selector.close_menu();await settle(10)
	await latency("garage_warm",selector.open_menu)
	check("garage_reopen",selector.overlay.visible)
	selector.close_menu();await settle(10)
	game.pause_menu.pause_game()
	await settle(8)
	var dashboard:Node=game.pause_menu.dashboard
	await latency("catalog_cold",dashboard.show_section.bind("cars"))
	check("all_256_catalog_entries",dashboard.car_filtered.size()==256)
	await visible_fill("catalog_first_visible_art",dashboard.car_scroller,func():return dashboard.car_rows,"row","photo")
	await trace("catalog_scroll",90,func(i:int):dashboard.car_scroller.scroll_vertical=roundi(dashboard.car_scroller.get_v_scroll_bar().max_value*maxf(0.0,minf(1.0,float(i)/15.0))))
	for q:String in ["Ford","Porsche","EV",""]:
		await latency("catalog_query_"+q,func():dashboard.car_search.text=q;dashboard.car_search.text_changed.emit(q))
		await settle(8)
	await settle(15);await capture("catalog")
	if "--scroll-only" in OS.get_cmdline_user_args():
		print("UI_PERF_JSON "+JSON.stringify(samples))
		print("UI CATALOG PERF: "+("PASS" if failures==0 else "FAIL"))
		quit(0 if failures==0 else 1);return
	await latency("map",dashboard.show_section.bind("map"))
	await trace("map_idle",60)
	await capture("map")
	await latency("crew",dashboard.show_section.bind("crew"))
	await latency("career",dashboard.show_section.bind("career"))
	game.pause_menu.resume_game()
	await settle(5)
	await latency("upgrade_inventory",game.quick_upgrades.open_menu)
	await capture("upgrades")
	game.quick_upgrades.close_menu()
	samples["memory"]={"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"video_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT)}
	print("UI_PERF_JSON "+JSON.stringify(samples))
	print("UI CATALOG PERF: "+("PASS" if failures==0 else "FAIL"))
	quit(0 if failures==0 else 1)
