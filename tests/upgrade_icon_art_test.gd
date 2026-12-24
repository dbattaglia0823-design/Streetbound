extends SceneTree
## All exact templates, family cache, native card/compare/inbox/reward,
## compact inventory layouts; optional actual GPU captures.
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:=0
var output:=""
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func settle(n:int=5)->void:
	for i in n:await process_frame
func capture(label:String)->void:
	if output.is_empty() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	check("gpu_capture_"+label,not shot.is_empty() and shot.save_png(output.path_join(label+".png"))==OK)
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	output=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	root.size=Vector2i(1440,900)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):quit(1);return
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await settle(15)
	var quick:CanvasLayer=game.quick_upgrades
	var wallet:VehicleOwnership=game.vehicle_ownership
	wallet.persist_enabled=false
	wallet.car_xp[wallet.active_id]=Progress.car_threshold(50)
	wallet.underground_reputation=100000
	game.vehicle.set_physics_process(false)
	var families:Dictionary={}
	var hashes:Dictionary={}
	var canonical_ok:=true
	var pixels_ok:=true
	var count:=0
	for part in Parts.all().values()+Parts.BLACK_MARKET.values():
		var key:String=quick._part_art_slot(part)
		var texture:Texture2D=quick._part_icon(key)
		var art_category: String=str(part.slot)
		if key.begins_with("supercharger-"):art_category="supercharger"
		var expected_indices: Dictionary={"engine":0,"turbo":1,"supercharger":2,"transmission":3,"tires":4,"suspension":5,"nitrous":6,"chassis":7,"bumpers":8,"protection":9,"cargo":10}
		var index: int=11 if key=="engine-high-rpm" else int(expected_indices[art_category])
		var atlas:=texture as AtlasTexture
		var expected_region:=Rect2((index%4)*362,floori(float(index)/4.0)*362,362,362)
		canonical_ok=canonical_ok and atlas!=null and atlas.atlas.resource_path=="res://assets/ui/upgrade_art/realistic_atlas.png" and atlas.region==expected_region and atlas.filter_clip
		var raw:=Parts.make_item(str(part.id),"up-%d"%(count+1),"icon-art-fixture")
		canonical_ok=canonical_ok and quick._part_art_slot(Parts.resolve_item(raw))==key
		if not families.has(key):
			if not hashes.has(index):
				var img:=atlas.get_image()
				var box:=img.get_used_rect()
				pixels_ok=pixels_ok and not img.is_empty() and img.get_size()==Vector2i(362,362) and box.size.x>=100 and box.size.y>=100 and img.get_pixel(0,0).a<.5
				var h:=HashingContext.new()
				h.start(HashingContext.HASH_SHA256);h.update(img.get_data())
				var digest:=h.finish().hex_encode()
				pixels_ok=pixels_ok and not hashes.values().has(digest)
				hashes[index]=digest
			families[key]={"texture":texture,"uid":raw.uid,"part":part}
			wallet.upgrade_inventory.append(raw)
		else:canonical_ok=canonical_ok and texture==families[key].texture
		count+=1
	check("all_163_templates_resolve_to_39_canonical_families",canonical_ok and count==163 and families.size()==39,[count,families.size()])
	check("all_12_high_resolution_raster_tiles_have_distinct_nonempty_pixels",pixels_ok and hashes.size()==12,hashes.size())
	for key in Parts.all_slots():
		check("category_icon_"+key,quick._part_icon(key)!=null and quick.inventory_categories[key].icon==quick._part_icon(key))
	check("missing_future_family_falls_back_to_category",quick._part_icon("engine-future-fixture")==quick._part_icon("engine"))
	check("roots_and_turbo_different_physical_icons",quick._part_icon("supercharger-roots")!=quick._part_icon("turbo-balanced"))
	var sc:Dictionary=Parts.resolve_item(wallet.get_upgrade_item(str(families["supercharger-roots"].uid)))
	quick.open_menu()
	for slot in Parts.all_slots():
		quick.inventory_categories[slot].pressed.emit()
		await settle()
		var seen:=0
		var card_ok:=true
		for item in wallet.upgrade_inventory:
			var resolved:=Parts.resolve_item(item)
			if resolved.slot!=slot:continue
			var button:=quick.picker_parts.get_node_or_null("Part_"+str(item.uid).replace("-","_")) as Button
			card_ok=card_ok and is_instance_valid(button)
			if is_instance_valid(button):
				var art:TextureRect=button.get_node("PartIcon")
				card_ok=card_ok and art.texture==quick._part_icon(quick._part_art_slot(resolved)) and art.modulate==quick._part_finish(resolved)
				button.pressed.emit()
				card_ok=card_ok and quick.comparison_art.texture==art.texture and quick.comparison_art.modulate==art.modulate
				seen+=1
		check("actual_card_and_comparison_icons_"+slot,card_ok and seen>0,seen)
		if slot=="engine" or slot=="turbo" or slot=="tires" or slot=="suspension":
			await capture("desktop_"+slot)
	# Selected Roots icon shown consistently on compact UI.
	root.size=Vector2i(960,600)
	await settle(8)
	quick.inventory_categories["turbo"].pressed.emit()
	await settle()
	quick._show_comparison(sc)
	check("compact_roots_preview_matches_family",quick.comparison_art.texture==quick._part_icon("supercharger-roots") and quick.comparison_art.modulate==quick._part_finish(sc))
	await capture("compact_induction")
	for slot in ["engine","tires","suspension","transmission","nitrous","chassis","bumpers","protection","cargo"]:
		quick.inventory_categories[slot].pressed.emit()
		await settle()
		await capture("compact_"+slot)
	quick.close_menu()
	# Genuine reward toast with same specific family and rolled finish.
	game._show_loot([sc],0,0)
	await settle()
	var images:Array=game._loot_panel.find_children("*","TextureRect",true,false)
	check("actual_reward_toast_uses_roots_icon_not_generic_turbo",images.size()==1 and images[0].texture==quick._part_icon("supercharger-roots") and images[0].modulate==quick._part_finish(sc))
	await capture("compact_reward_toast")
	if is_instance_valid(game._loot_timer):game._loot_timer.kill()
	if is_instance_valid(game._loot_panel):game._loot_panel.queue_free()
	wallet.inbox.persistent=false
	var overflow:=Parts.make_item("supercharger-roots-legendary","up-7777","icon-inbox")
	check("inbox_fixture",wallet.inbox.enqueue([overflow]))
	quick.open_menu()
	quick._open_locker()
	await settle()
	check("actual_reward_inbox_family_and_finish",quick.locker_items.item_count==1 and quick.locker_items.get_item_icon(0)==quick._part_icon("supercharger-roots") and quick.locker_items.get_item_icon_modulate(0)==quick._part_finish(Parts.resolve_item(overflow)))
	quick._close_locker()
	quick.close_menu()
	game.queue_free()
	await settle()
	print("UPGRADE ICON ART: %s"%["PASS" if failures==0 else "FAIL"])
	quit(1 if failures else 0)
